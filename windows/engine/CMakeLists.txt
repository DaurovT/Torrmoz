# Builds the torrent engine as one shared library for the .NET app:
# torrmoz_engine.dll on Windows, libtorrmoz_engine.dylib on macOS (for development).
# It is the same C bridge over libtransmission that the Mac app uses.
cmake_minimum_required(VERSION 3.20)
project(torrmoz_engine C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

set(ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../..")

foreach(option ENABLE_DAEMON ENABLE_GTK ENABLE_QT ENABLE_MAC ENABLE_UTILS ENABLE_CLI ENABLE_TESTS
        ENABLE_NLS INSTALL_WEB INSTALL_DOC INSTALL_LIB REBUILD_WEB RUN_CLANG_TIDY)
    set(${option} OFF CACHE BOOL "" FORCE)
endforeach()
# Use the dependencies bundled with Transmission; only curl and the crypto library come from outside.
foreach(library EVENT2 DEFLATE DHT MINIUPNPC NATPMP UTP B64 PSL)
    set(USE_SYSTEM_${library} OFF CACHE STRING "" FORCE)
endforeach()
if(APPLE)
    set(WITH_CRYPTO ccrypto CACHE STRING "" FORCE)
else()
    set(WITH_CRYPTO openssl CACHE STRING "" FORCE)
endif()

add_subdirectory("${ROOT}/Vendor/transmission" transmission EXCLUDE_FROM_ALL)

add_library(torrmoz_engine SHARED "${ROOT}/Sources/CTorrentEngine/engine_bridge.cpp")
target_include_directories(torrmoz_engine PRIVATE "${ROOT}/Sources/CTorrentEngine/include")
target_link_libraries(torrmoz_engine PRIVATE transmission)
# Export the te_* functions without decorating the header shared with Swift.
set_target_properties(torrmoz_engine PROPERTIES WINDOWS_EXPORT_ALL_SYMBOLS ON)
