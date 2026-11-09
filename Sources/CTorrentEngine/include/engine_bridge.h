// Plain C interface over libtransmission (which is C++).
// Swift talks only to this header, so the engine can later be swapped
// (e.g. for libtorrent) without touching the app.

#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct te_session te_session;

typedef enum te_activity {
    TE_ACTIVITY_STOPPED = 0,
    TE_ACTIVITY_CHECK_WAIT = 1,
    TE_ACTIVITY_CHECK = 2,
    TE_ACTIVITY_DOWNLOAD_WAIT = 3,
    TE_ACTIVITY_DOWNLOAD = 4,
    TE_ACTIVITY_SEED_WAIT = 5,
    TE_ACTIVITY_SEED = 6
} te_activity;

typedef enum te_error_kind {
    TE_ERROR_NONE = 0,
    TE_ERROR_TRACKER_WARNING = 1,
    TE_ERROR_TRACKER_ERROR = 2,
    TE_ERROR_LOCAL = 3
} te_error_kind;

typedef enum te_event {
    TE_EVENT_METADATA_READY = 1, // magnet link finished fetching the file list
    TE_EVENT_COMPLETED = 2 // all wanted files are downloaded
} te_event;

typedef struct te_stat {
    int32_t id;
    int32_t activity; // te_activity
    int32_t error_kind; // te_error_kind
    bool has_metadata;
    float metadata_progress; // 0...1
    float percent_done; // 0...1, of the wanted files
    float recheck_progress; // 0...1 while checking files
    float ratio;
    double down_bytes_per_sec;
    double up_bytes_per_sec;
    int64_t eta_seconds; // < 0 when unknown
    uint64_t size_when_done; // bytes of the wanted files
    uint64_t left_until_done;
    uint64_t total_size; // bytes of the whole torrent
    uint64_t uploaded_ever;
    uint32_t peers_connected;
    uint32_t peers_sending_to_us;
    int64_t added_date; // unix time
    int64_t done_date; // unix time, 0 if not done
} te_stat;

typedef struct te_file {
    uint64_t length;
    uint64_t have;
    double progress;
    bool wanted;
} te_file;

/// Called on the engine's own thread. Hop to the main thread before touching UI.
typedef void (*te_event_callback)(int32_t torrent_id, int32_t event, void* context);

// MARK: Session

/// Opens a session. `config_dir` keeps resume files and settings; it is created if missing.
te_session* te_session_open(char const* config_dir, char const* download_dir);
void te_session_close(te_session* session);
void te_session_set_event_callback(te_session* session, te_event_callback callback, void* context);
/// Restores torrents saved by an earlier session. Returns how many were loaded.
size_t te_session_load_torrents(te_session* session);
void te_session_speed(te_session* session, double* down_bytes_per_sec, double* up_bytes_per_sec);
/// Turns the global speed limit on or off. Limits are in kB/s (1 kB = 1000 bytes).
void te_session_set_speed_limit(te_session* session, bool enabled, uint32_t down_kbps, uint32_t up_kbps);
bool te_session_is_speed_limited(te_session* session);
void te_session_set_download_dir(te_session* session, char const* download_dir);
uint16_t te_session_peer_port(te_session* session);

// MARK: Adding
// Return the new torrent's id (> 0), or 0 on failure with a message in *error
// (free it with te_free). `download_dir` may be NULL to use the session default.
// If the torrent is already in the session, its existing id is returned.

int32_t te_add_magnet(te_session* session, char const* magnet, char const* download_dir, bool paused, char** error);
int32_t te_add_torrent_file(te_session* session, char const* path, char const* download_dir, bool paused, char** error);

// MARK: Torrents

/// Writes up to `capacity` ids into `out`; returns the total number of torrents.
size_t te_torrent_ids(te_session* session, int32_t* out, size_t capacity);
bool te_torrent_stat(te_session* session, int32_t id, te_stat* out);
/// Strings below are malloc'ed; free them with te_free. NULL if the torrent is gone.
char* te_torrent_name(te_session* session, int32_t id);
char* te_torrent_error_string(te_session* session, int32_t id);
char* te_torrent_magnet(te_session* session, int32_t id);
char* te_torrent_download_dir(te_session* session, int32_t id);

size_t te_torrent_file_count(te_session* session, int32_t id);
/// `name` (optional) receives the file's path inside the torrent; free it with te_free.
bool te_torrent_file(te_session* session, int32_t id, size_t index, te_file* out, char** name);
void te_torrent_set_files_wanted(te_session* session, int32_t id, uint32_t const* indices, size_t count, bool wanted);

/// Points the torrent at another folder without moving data (used before the first start).
void te_torrent_set_download_dir(te_session* session, int32_t id, char const* download_dir);
/// Re-checks the data on disk, e.g. after files were changed outside the app.
void te_torrent_verify(te_session* session, int32_t id);

void te_torrent_start(te_session* session, int32_t id);
void te_torrent_stop(te_session* session, int32_t id);
/// Removes the torrent from the session. Data files are never deleted here:
/// the app moves them to the Trash itself, so the user can undo.
void te_torrent_remove(te_session* session, int32_t id);

void te_free(void* pointer);

#ifdef __cplusplus
}
#endif
