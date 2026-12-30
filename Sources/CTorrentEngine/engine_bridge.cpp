#include "engine_bridge.h"

#include <algorithm>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <string>
#include <string_view>
#include <vector>

#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#endif

#include "libtransmission/transmission.h"
#include "libtransmission/error.h"
#include "libtransmission/log.h"
#include "libtransmission/quark.h"
#include "libtransmission/variant.h"

// Declared in libtransmission/utils.h, which pulls in headers we don't need here.
// Every Transmission client calls it once before creating a session: it sets up
// networking and the settings (de)serializers.
void tr_lib_init();

// libtransmission reports speeds in kB/s where 1 kB = 1000 bytes.
static constexpr double BytesPerKB = 1000.0;

struct te_session
{
    tr_session* handle = nullptr;
    te_event_callback callback = nullptr;
    void* context = nullptr;
};

namespace
{

// All paths crossing this API are UTF-8. std::filesystem would read a plain
// char* in the ANSI code page on Windows and mangle non-Latin folder names.
std::filesystem::path utf8_path(char const* text)
{
#ifdef _WIN32
    auto const length = MultiByteToWideChar(CP_UTF8, 0, text, -1, nullptr, 0);
    if (length <= 1)
    {
        return {};
    }
    auto wide = std::wstring(static_cast<size_t>(length), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, text, -1, wide.data(), length);
    wide.resize(static_cast<size_t>(length - 1));
    return std::filesystem::path{ wide };
#else
    return std::filesystem::path{ text };
#endif
}

char* copy_string(std::string_view text)
{
    auto* out = static_cast<char*>(std::malloc(text.size() + 1));
    if (out != nullptr)
    {
        std::memcpy(out, text.data(), text.size());
        out[text.size()] = '\0';
    }
    return out;
}

void set_error(char** error, std::string_view message)
{
    if (error != nullptr)
    {
        *error = copy_string(message);
    }
}

tr_torrent* find(te_session* session, int32_t id)
{
    if (session == nullptr || session->handle == nullptr || id <= 0)
    {
        return nullptr;
    }
    return tr_torrentFindFromId(session->handle, id);
}

void emit(te_session* session, tr_torrent* torrent, te_event event)
{
    if (session != nullptr && session->callback != nullptr && torrent != nullptr)
    {
        session->callback(tr_torrentId(torrent), event, session->context);
    }
}

void on_completeness(tr_torrent* torrent, tr_completeness completeness, bool was_running, void* user_data)
{
    if (completeness != TR_LEECH && was_running)
    {
        emit(static_cast<te_session*>(user_data), torrent, TE_EVENT_COMPLETED);
    }
}

void on_metadata(tr_session* /*session*/, tr_torrent* torrent, void* user_data)
{
    emit(static_cast<te_session*>(user_data), torrent, TE_EVENT_METADATA_READY);
}

int32_t add_with_ctor(te_session* session, tr_ctor* ctor, char const* download_dir, bool paused, char** error)
{
    if (download_dir != nullptr && *download_dir != '\0')
    {
        tr_ctorSetDownloadDir(ctor, TR_FORCE, download_dir);
    }
    tr_ctorSetPaused(ctor, TR_FORCE, paused);

    tr_torrent* duplicate = nullptr;
    tr_torrent* torrent = tr_torrentNew(ctor, &duplicate);
    tr_ctorFree(ctor);

    if (torrent != nullptr)
    {
        return tr_torrentId(torrent);
    }
    if (duplicate != nullptr)
    {
        return tr_torrentId(duplicate);
    }
    set_error(error, "The torrent could not be added");
    return 0;
}

} // namespace

// MARK: Session

te_session* te_session_open(char const* config_dir, char const* download_dir)
{
    if (config_dir == nullptr || download_dir == nullptr)
    {
        return nullptr;
    }

    tr_lib_init();

    std::error_code ignored;
    std::filesystem::create_directories(utf8_path(config_dir), ignored);
    std::filesystem::create_directories(utf8_path(download_dir), ignored);

    auto settings = tr_sessionLoadSettings(config_dir);

    // PRD P10: networking is set up automatically and not exposed in the UI.
    tr_variantDictAddStr(&settings, TR_KEY_download_dir, download_dir);
    tr_variantDictAddBool(&settings, TR_KEY_port_forwarding_enabled, true);
    tr_variantDictAddBool(&settings, TR_KEY_dht_enabled, true);
    tr_variantDictAddBool(&settings, TR_KEY_pex_enabled, true);
    tr_variantDictAddBool(&settings, TR_KEY_lpd_enabled, true);
    tr_variantDictAddBool(&settings, TR_KEY_utp_enabled, true);
    tr_variantDictAddInt(&settings, TR_KEY_encryption, TR_ENCRYPTION_PREFERRED);
    tr_variantDictAddBool(&settings, TR_KEY_rpc_enabled, false);
    tr_variantDictAddInt(&settings, TR_KEY_message_level, TR_LOG_WARN);
    tr_variantDictAddBool(&settings, TR_KEY_start_added_torrents, true);
    // No queue and no ratio rules in v1.0: everything added runs at once and seeds until paused.
    tr_variantDictAddBool(&settings, TR_KEY_download_queue_enabled, false);
    tr_variantDictAddBool(&settings, TR_KEY_seed_queue_enabled, false);
    tr_variantDictAddBool(&settings, TR_KEY_ratio_limit_enabled, false);
    tr_variantDictAddBool(&settings, TR_KEY_idle_seeding_limit_enabled, false);

    auto* session = new te_session{};
    session->handle = tr_sessionInit(config_dir, false, settings);
    if (session->handle == nullptr)
    {
        delete session;
        return nullptr;
    }

    tr_sessionSetCompletenessCallback(session->handle, on_completeness, session);
    tr_sessionSetMetadataCallback(session->handle, on_metadata, session);
    return session;
}

void te_session_close(te_session* session)
{
    if (session == nullptr)
    {
        return;
    }
    if (session->handle != nullptr)
    {
        tr_sessionSetCompletenessCallback(session->handle, nullptr, nullptr);
        tr_sessionSetMetadataCallback(session->handle, nullptr, nullptr);
        // Wait at most a few seconds for trackers to hear "stopped"; the default 15 s makes quitting feel stuck.
        tr_sessionClose(session->handle, 5);
    }
    delete session;
}

void te_session_set_event_callback(te_session* session, te_event_callback callback, void* context)
{
    if (session != nullptr)
    {
        session->callback = callback;
        session->context = context;
    }
}

size_t te_session_load_torrents(te_session* session)
{
    if (session == nullptr || session->handle == nullptr)
    {
        return 0;
    }
    tr_ctor* ctor = tr_ctorNew(session->handle);
    auto const count = tr_sessionLoadTorrents(session->handle, ctor);
    tr_ctorFree(ctor);
    return count;
}

void te_session_speed(te_session* session, double* down_bytes_per_sec, double* up_bytes_per_sec)
{
    double down = 0;
    double up = 0;
    if (session != nullptr && session->handle != nullptr)
    {
        down = tr_sessionGetRawSpeed_KBps(session->handle, TR_DOWN) * BytesPerKB;
        up = tr_sessionGetRawSpeed_KBps(session->handle, TR_UP) * BytesPerKB;
    }
    if (down_bytes_per_sec != nullptr)
    {
        *down_bytes_per_sec = down;
    }
    if (up_bytes_per_sec != nullptr)
    {
        *up_bytes_per_sec = up;
    }
}

void te_session_set_speed_limit(te_session* session, bool enabled, uint32_t down_kbps, uint32_t up_kbps)
{
    if (session == nullptr || session->handle == nullptr)
    {
        return;
    }
    tr_sessionSetSpeedLimit_KBps(session->handle, TR_DOWN, down_kbps);
    tr_sessionSetSpeedLimit_KBps(session->handle, TR_UP, up_kbps);
    tr_sessionLimitSpeed(session->handle, TR_DOWN, enabled);
    tr_sessionLimitSpeed(session->handle, TR_UP, enabled);
}

bool te_session_is_speed_limited(te_session* session)
{
    if (session == nullptr || session->handle == nullptr)
    {
        return false;
    }
    return tr_sessionIsSpeedLimited(session->handle, TR_DOWN);
}

void te_session_set_download_dir(te_session* session, char const* download_dir)
{
    if (session != nullptr && session->handle != nullptr && download_dir != nullptr)
    {
        tr_sessionSetDownloadDir(session->handle, download_dir);
    }
}

uint16_t te_session_peer_port(te_session* session)
{
    if (session == nullptr || session->handle == nullptr)
    {
        return 0;
    }
    return tr_sessionGetPeerPort(session->handle);
}

// MARK: Adding

int32_t te_add_magnet(te_session* session, char const* magnet, char const* download_dir, bool paused, char** error)
{
    if (session == nullptr || session->handle == nullptr || magnet == nullptr)
    {
        set_error(error, "No session or magnet link");
        return 0;
    }
    tr_ctor* ctor = tr_ctorNew(session->handle);
    tr_error parse_error;
    if (!tr_ctorSetMetainfoFromMagnetLink(ctor, magnet, &parse_error))
    {
        tr_ctorFree(ctor);
        set_error(error, parse_error ? parse_error.message() : std::string_view{ "Invalid magnet link" });
        return 0;
    }
    return add_with_ctor(session, ctor, download_dir, paused, error);
}

int32_t te_add_torrent_file(te_session* session, char const* path, char const* download_dir, bool paused, char** error)
{
    if (session == nullptr || session->handle == nullptr || path == nullptr)
    {
        set_error(error, "No session or file path");
        return 0;
    }
    tr_ctor* ctor = tr_ctorNew(session->handle);
    tr_error parse_error;
    if (!tr_ctorSetMetainfoFromFile(ctor, path, &parse_error))
    {
        tr_ctorFree(ctor);
        set_error(error, parse_error ? parse_error.message() : std::string_view{ "Invalid .torrent file" });
        return 0;
    }
    return add_with_ctor(session, ctor, download_dir, paused, error);
}

// MARK: Torrents

size_t te_torrent_ids(te_session* session, int32_t* out, size_t capacity)
{
    if (session == nullptr || session->handle == nullptr)
    {
        return 0;
    }
    auto const total = tr_sessionGetAllTorrents(session->handle, nullptr, 0);
    if (out == nullptr || capacity == 0)
    {
        return total;
    }
    std::vector<tr_torrent*> torrents(total);
    auto const filled = tr_sessionGetAllTorrents(session->handle, torrents.data(), torrents.size());
    auto const n = std::min({ filled, torrents.size(), capacity });
    for (size_t i = 0; i < n; ++i)
    {
        out[i] = tr_torrentId(torrents[i]);
    }
    return total;
}

bool te_torrent_stat(te_session* session, int32_t id, te_stat* out)
{
    auto* torrent = find(session, id);
    if (torrent == nullptr || out == nullptr)
    {
        return false;
    }
    tr_stat const* st = tr_torrentStat(torrent);
    if (st == nullptr)
    {
        return false;
    }

    *out = te_stat{};
    out->id = st->id;
    out->activity = static_cast<int32_t>(st->activity);
    out->error_kind = static_cast<int32_t>(st->error);
    out->has_metadata = tr_torrentHasMetadata(torrent);
    out->metadata_progress = st->metadataPercentComplete;
    out->percent_done = st->percentDone;
    out->recheck_progress = st->recheckProgress;
    out->ratio = st->ratio;
    out->down_bytes_per_sec = st->pieceDownloadSpeed_KBps * BytesPerKB;
    out->up_bytes_per_sec = st->pieceUploadSpeed_KBps * BytesPerKB;
    out->eta_seconds = st->eta;
    out->size_when_done = st->sizeWhenDone;
    out->left_until_done = st->leftUntilDone;
    out->total_size = tr_torrentView(torrent).total_size;
    out->uploaded_ever = st->uploadedEver;
    out->peers_connected = st->peersConnected;
    out->peers_sending_to_us = st->peersSendingToUs;
    out->added_date = st->addedDate;
    out->done_date = st->doneDate;
    return true;
}

char* te_torrent_name(te_session* session, int32_t id)
{
    auto* torrent = find(session, id);
    return torrent != nullptr ? copy_string(tr_torrentName(torrent)) : nullptr;
}

char* te_torrent_error_string(te_session* session, int32_t id)
{
    auto* torrent = find(session, id);
    if (torrent == nullptr)
    {
        return nullptr;
    }
    tr_stat const* st = tr_torrentStat(torrent);
    char const* text = st != nullptr && st->errorString != nullptr ? st->errorString : "";
    return copy_string(text);
}

char* te_torrent_magnet(te_session* session, int32_t id)
{
    auto* torrent = find(session, id);
    return torrent != nullptr ? copy_string(tr_torrentGetMagnetLink(torrent)) : nullptr;
}

char* te_torrent_download_dir(te_session* session, int32_t id)
{
    auto* torrent = find(session, id);
    if (torrent == nullptr)
    {
        return nullptr;
    }
    char const* dir = tr_torrentGetDownloadDir(torrent);
    return copy_string(dir != nullptr ? dir : "");
}

size_t te_torrent_file_count(te_session* session, int32_t id)
{
    auto* torrent = find(session, id);
    return torrent != nullptr ? tr_torrentFileCount(torrent) : 0;
}

bool te_torrent_file(te_session* session, int32_t id, size_t index, te_file* out, char** name)
{
    auto* torrent = find(session, id);
    if (torrent == nullptr || index >= tr_torrentFileCount(torrent))
    {
        return false;
    }
    auto const file = tr_torrentFile(torrent, static_cast<tr_file_index_t>(index));
    if (out != nullptr)
    {
        out->length = file.length;
        out->have = file.have;
        out->progress = file.progress;
        out->wanted = file.wanted;
    }
    if (name != nullptr)
    {
        *name = copy_string(file.name != nullptr ? file.name : "");
    }
    return true;
}

void te_torrent_set_files_wanted(te_session* session, int32_t id, uint32_t const* indices, size_t count, bool wanted)
{
    auto* torrent = find(session, id);
    if (torrent != nullptr && indices != nullptr && count > 0)
    {
        auto const files = std::vector<tr_file_index_t>(indices, indices + count);
        tr_torrentSetFileDLs(torrent, files.data(), static_cast<tr_file_index_t>(files.size()), wanted);
    }
}

void te_torrent_set_download_dir(te_session* session, int32_t id, char const* download_dir)
{
    if (auto* torrent = find(session, id); torrent != nullptr && download_dir != nullptr)
    {
        tr_torrentSetLocation(torrent, download_dir, false, nullptr);
    }
}

void te_torrent_verify(te_session* session, int32_t id)
{
    if (auto* torrent = find(session, id); torrent != nullptr)
    {
        tr_torrentVerify(torrent);
    }
}

void te_torrent_start(te_session* session, int32_t id)
{
    if (auto* torrent = find(session, id); torrent != nullptr)
    {
        tr_torrentStart(torrent);
    }
}

void te_torrent_stop(te_session* session, int32_t id)
{
    if (auto* torrent = find(session, id); torrent != nullptr)
    {
        tr_torrentStop(torrent);
    }
}

void te_torrent_remove(te_session* session, int32_t id)
{
    if (auto* torrent = find(session, id); torrent != nullptr)
    {
        tr_torrentRemove(torrent, false, nullptr, nullptr);
    }
}

void te_free(void* pointer)
{
    std::free(pointer);
}
