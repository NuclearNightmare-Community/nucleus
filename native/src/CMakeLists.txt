set(TARGET CoreNative)

configure_file(core_config.hpp.in ${CMAKE_CURRENT_BINARY_DIR}/core_config.hpp @ONLY)

# Mod Manager v2 story 2: Monocypher 4.0.2 (CC0-1.0 OR BSD-2-Clause; third_party/monocypher-4.0.2/README.md) for
# Ed25519 and BLAKE2b, which Windows CNG lacks. Two static builds of the two unmodified C files: one with the shared C
# runtime for core's DLL, one with the static C runtime for the catalog test exe.
set(MONOCYPHER_DIR ${CMAKE_CURRENT_SOURCE_DIR}/../third_party/monocypher-4.0.2/src)
set(MONOCYPHER_SRC ${MONOCYPHER_DIR}/monocypher.c ${MONOCYPHER_DIR}/optional/monocypher-ed25519.c)
add_library(CoreMonocypher STATIC ${MONOCYPHER_SRC})
target_include_directories(CoreMonocypher PUBLIC ${MONOCYPHER_DIR})
target_compile_options(CoreMonocypher PRIVATE /O2 /W3)
set_target_properties(CoreMonocypher PROPERTIES MSVC_RUNTIME_LIBRARY "MultiThreadedDLL")
add_library(CoreMonocypherMT STATIC ${MONOCYPHER_SRC})
target_include_directories(CoreMonocypherMT PUBLIC ${MONOCYPHER_DIR})
target_compile_options(CoreMonocypherMT PRIVATE /O2 /W3)
set_target_properties(CoreMonocypherMT PROPERTIES MSVC_RUNTIME_LIBRARY "MultiThreaded")
# Mod Manager v2 story 5: miniz 3.0.2 (MIT; third_party/miniz-3.0.2/README.md) for raw Deflate inflate (tinfl) and
# CRC-32 in core's zip reader, which Windows lacks. Built like Monocypher: one static library per C runtime, the
# unmodified miniz.c with its archive, stdio, time and zlib-name parts compiled out.
set(MINIZ_DIR ${CMAKE_CURRENT_SOURCE_DIR}/../third_party/miniz-3.0.2)
set(MINIZ_DEFS MINIZ_NO_STDIO MINIZ_NO_TIME MINIZ_NO_ARCHIVE_APIS MINIZ_NO_ZLIB_COMPATIBLE_NAMES)
# Core story 52: NDEBUG for miniz.c only, so its assert()s are compiled out: each embedded the build folder's path
# (__FILE__, with the Windows user name) in main.dll, and the map kit's zip guard refuses a base pack carrying it.
add_library(CoreMiniz STATIC ${MINIZ_DIR}/miniz.c)
target_include_directories(CoreMiniz PUBLIC ${MINIZ_DIR})
target_compile_definitions(CoreMiniz PUBLIC ${MINIZ_DEFS})
target_compile_definitions(CoreMiniz PRIVATE NDEBUG)
target_compile_options(CoreMiniz PRIVATE /O2 /W3)
set_target_properties(CoreMiniz PROPERTIES MSVC_RUNTIME_LIBRARY "MultiThreadedDLL")
add_library(CoreMinizMT STATIC ${MINIZ_DIR}/miniz.c)
target_include_directories(CoreMinizMT PUBLIC ${MINIZ_DIR})
target_compile_definitions(CoreMinizMT PUBLIC ${MINIZ_DEFS})
target_compile_definitions(CoreMinizMT PRIVATE NDEBUG)
target_compile_options(CoreMinizMT PRIVATE /O2 /W3)
set_target_properties(CoreMinizMT PROPERTIES MSVC_RUNTIME_LIBRARY "MultiThreaded")
# The catalog's code (JSON, minisign, the verify.ps1 port, fetching), shared by core's DLL and the test exe.
set(CATALOG_SRC catalog/json.cpp catalog/minisig.cpp catalog/verify.cpp catalog/fetch.cpp catalog/added.cpp catalog/registry.cpp)
# Mod Manager v2 story 3: staged changes (the plan, the layout and targets, SHA-256 through CNG; the apply engine),
# shared by core's DLL (status, start, ack) and the relaunch helper (which applies). Windows and the C++ library only.
# Mod Manager v2 story 11: the pause record, the switch builders and the install-while-paused mapping (stage/pause.cpp).
set(STAGE_SRC stage/plan.cpp stage/apply.cpp stage/pause.cpp)
# Mod Manager v2 story 5: the zip reader and the install stage writer (<Core>_CatalogStage), on top of the catalog and
# stage code; core's DLL and the catalog test exe (never the helper, which only copies hashed files).
set(INSTALL_SRC stage/zip.cpp stage/install.cpp stage/sources.cpp)
# Core story 50: images from files (the path rule, links, the strict PNG check and the staged canonical copy; miniz and
# CNG), shared by core's DLL (image.cpp: <Core>_ImageFile) and the image test exe.
set(IMAGE_SRC image/png.cpp image/file.cpp)
# Core story 58: Steam Input through the game's loaded steam_api64.dll (own declarations, no Steamworks SDK) and the pure
# key and family mapping, shared by core's DLL (padglyph.cpp: <Core>_PadGlyph, <Core>_PadFamily) and the pad glyph test exe.
set(PADGLYPH_SRC padglyph/steam_input.cpp)
# Core story 67: the read-only Saved folder listing and the Saved/Desktop paths (pure helpers), shared by core's DLL
# (listdir.cpp: <Core>_ListDir, <Core>_Path) and the list dir test exe.
set(LISTDIR_SRC listdir/dir.cpp)

add_library(${TARGET} SHARED dllmain.cpp core_shared.cpp objectives.cpp intercept.cpp restart.cpp apply.cpp pause.cpp catalog.cpp image.cpp tabkeys.cpp evac.cpp padglyph.cpp menustyle.cpp minimap.cpp listdir.cpp mapguard.cpp ${LISTDIR_SRC} ${PADGLYPH_SRC} ${CATALOG_SRC} ${STAGE_SRC} ${INSTALL_SRC} ${IMAGE_SRC})
target_include_directories(${TARGET} PRIVATE . ${CMAKE_CURRENT_BINARY_DIR})
target_link_libraries(${TARGET} PUBLIC UE4SS)
target_link_libraries(${TARGET} PRIVATE CoreMonocypher CoreMiniz PolyHook_2 winhttp bcrypt crypt32 shell32 ole32)
# Record only the PDB's file name in the DLL, not the absolute build path (which contains the Windows user name).
target_link_options(${TARGET} PRIVATE "/PDBALTPATH:%_PDB%")

# Mod Manager v2 story 6: the test flavour of core's main.dll (build.ps1 -TestCatalog: native/build-test/main.dll, never
# packaged; the package step refuses a main.dll carrying its marker). The same sources with CORE_CATALOG_TEST: it reads
# <Core>Data/catalog-test.json (test keys, a named proxy, a pinned certificate) for the VM's fixture catalog.
set(CATALOG_DLL_TEST_TARGET CoreNativeCatalogTest)
add_library(${CATALOG_DLL_TEST_TARGET} SHARED EXCLUDE_FROM_ALL dllmain.cpp core_shared.cpp objectives.cpp intercept.cpp restart.cpp apply.cpp pause.cpp catalog.cpp image.cpp tabkeys.cpp evac.cpp padglyph.cpp menustyle.cpp minimap.cpp listdir.cpp mapguard.cpp ${LISTDIR_SRC} ${PADGLYPH_SRC} ${CATALOG_SRC} ${STAGE_SRC} ${INSTALL_SRC} ${IMAGE_SRC})
target_include_directories(${CATALOG_DLL_TEST_TARGET} PRIVATE . ${CMAKE_CURRENT_BINARY_DIR})
target_compile_definitions(${CATALOG_DLL_TEST_TARGET} PRIVATE CORE_CATALOG_TEST=1)
target_link_libraries(${CATALOG_DLL_TEST_TARGET} PUBLIC UE4SS)
target_link_libraries(${CATALOG_DLL_TEST_TARGET} PRIVATE CoreMonocypher CoreMiniz PolyHook_2 winhttp bcrypt crypt32 shell32 ole32)
target_link_options(${CATALOG_DLL_TEST_TARGET} PRIVATE "/PDBALTPATH:%_PDB%")

# Core's test-only DLL (test/SkelNative, never shipped): core's objectives code built with CORE_OBJECTIVES_TEST, for the
# bad-input scenario's forced missing struct member.
set(TEST_TARGET CoreNativeTest)
add_library(${TEST_TARGET} SHARED ${CMAKE_CURRENT_SOURCE_DIR}/../../test/SkelNative/skel_native.cpp core_shared.cpp objectives.cpp)
target_include_directories(${TEST_TARGET} PRIVATE . ${CMAKE_CURRENT_BINARY_DIR})
target_compile_definitions(${TEST_TARGET} PRIVATE CORE_OBJECTIVES_TEST=1)
target_link_libraries(${TEST_TARGET} PUBLIC UE4SS)
target_link_options(${TEST_TARGET} PRIVATE "/PDBALTPATH:%_PDB%")

# Core story 45 (Mod Manager story 8): the relaunch helper <name>Restart.exe (packaged as Mods/<name>/bin/). A GUI
# program (no window, no console) linking only Windows system libraries and the static C runtime, never UE4SS.
set(RESTART_TARGET ${CORE_NAME}Restart)
# Mod Manager v2 story 3: it also applies staged changes (stage/), hashing with CNG (bcrypt).
add_executable(${RESTART_TARGET} WIN32 restart_helper.cpp ${STAGE_SRC})
target_include_directories(${RESTART_TARGET} PRIVATE . ${CMAKE_CURRENT_BINARY_DIR})
target_compile_definitions(${RESTART_TARGET} PRIVATE UNICODE _UNICODE)
set_target_properties(${RESTART_TARGET} PROPERTIES MSVC_RUNTIME_LIBRARY "MultiThreaded" CXX_STANDARD 20 CXX_STANDARD_REQUIRED ON)
target_link_libraries(${RESTART_TARGET} PRIVATE shell32 ole32 bcrypt)
target_link_options(${RESTART_TARGET} PRIVATE "/PDBALTPATH:%_PDB%")

# Its test build <name>RestartTest.exe (native/test/restart-helper.tests.ps1, never packaged): a console program with
# CORE_RESTART_TEST (--record instead of launching, --timeout-ms, --probe-mode; apply mode: --root, --fail-after,
# --crash-after for native/test/apply.tests.ps1).
set(RESTART_TEST_TARGET ${CORE_NAME}RestartTest)
add_executable(${RESTART_TEST_TARGET} restart_helper.cpp ${STAGE_SRC})
target_include_directories(${RESTART_TEST_TARGET} PRIVATE . ${CMAKE_CURRENT_BINARY_DIR})
target_compile_definitions(${RESTART_TEST_TARGET} PRIVATE UNICODE _UNICODE CORE_RESTART_TEST=1)
set_target_properties(${RESTART_TEST_TARGET} PROPERTIES MSVC_RUNTIME_LIBRARY "MultiThreaded" CXX_STANDARD 20 CXX_STANDARD_REQUIRED ON)
target_link_libraries(${RESTART_TEST_TARGET} PRIVATE shell32 ole32 bcrypt)
target_link_options(${RESTART_TEST_TARGET} PRIVATE "/PDBALTPATH:%_PDB%")

# Mod Manager v2 story 2: <name>CatalogTest.exe (native/test/catalog.tests.ps1, never packaged), a console program with
# CORE_CATALOG_TEST: verify.ps1's parameters and output over core's catalog code, plus a named proxy and a pinned server
# certificate for the local HTTPS fixture server. Windows system libraries and the static C runtime only, never UE4SS.
set(CATALOG_TEST_TARGET ${CORE_NAME}CatalogTest)
# Story 5: also the stage code and miniz, for -Stage (a temp install layout under -Root).
add_executable(${CATALOG_TEST_TARGET} catalog_cli.cpp ${CATALOG_SRC} ${STAGE_SRC} ${INSTALL_SRC})
target_include_directories(${CATALOG_TEST_TARGET} PRIVATE . ${CMAKE_CURRENT_BINARY_DIR})
target_compile_definitions(${CATALOG_TEST_TARGET} PRIVATE UNICODE _UNICODE CORE_CATALOG_TEST=1)
target_compile_options(${CATALOG_TEST_TARGET} PRIVATE /O2 /utf-8)
set_target_properties(${CATALOG_TEST_TARGET} PROPERTIES MSVC_RUNTIME_LIBRARY "MultiThreaded" CXX_STANDARD 20 CXX_STANDARD_REQUIRED ON)
target_link_libraries(${CATALOG_TEST_TARGET} PRIVATE CoreMonocypherMT CoreMinizMT winhttp bcrypt crypt32)
target_link_options(${CATALOG_TEST_TARGET} PRIVATE "/PDBALTPATH:%_PDB%")

# Core story 50: <name>ImageTest.exe (native/test/image.tests.ps1, never packaged), a console program over the image code:
# --root <ue4ss folder> --where <folder|:cache> --name <n> [--name ...] --max-bytes --min-px --max-px [--max-files]; one
# line per name, "ok <w> <h>" or "fail <reason>". Windows system libraries and the static C runtime only.
set(IMAGE_TEST_TARGET ${CORE_NAME}ImageTest)
add_executable(${IMAGE_TEST_TARGET} image_cli.cpp ${IMAGE_SRC} stage/plan.cpp)
target_include_directories(${IMAGE_TEST_TARGET} PRIVATE . ${CMAKE_CURRENT_BINARY_DIR})
target_compile_definitions(${IMAGE_TEST_TARGET} PRIVATE UNICODE _UNICODE)
target_compile_options(${IMAGE_TEST_TARGET} PRIVATE /O2 /utf-8)
set_target_properties(${IMAGE_TEST_TARGET} PROPERTIES MSVC_RUNTIME_LIBRARY "MultiThreaded" CXX_STANDARD 20 CXX_STANDARD_REQUIRED ON)
target_link_libraries(${IMAGE_TEST_TARGET} PRIVATE CoreMinizMT bcrypt)
target_link_options(${IMAGE_TEST_TARGET} PRIVATE "/PDBALTPATH:%_PDB%")

# Core story 57: <name>EvacTest.exe (native/test/evac.tests.ps1, never packaged), a console program over the evac's pure
# geometry (evac/geom.hpp, header-only, no UE4SS): "start" (the helicopter's start) and "match" (the nearest computer
# within 100 uu). The C runtime is linked in statically; it imports only Windows system libraries.
set(EVAC_TEST_TARGET ${CORE_NAME}EvacTest)
add_executable(${EVAC_TEST_TARGET} evac_cli.cpp)
target_include_directories(${EVAC_TEST_TARGET} PRIVATE .)
target_compile_options(${EVAC_TEST_TARGET} PRIVATE /O2 /utf-8)
set_target_properties(${EVAC_TEST_TARGET} PROPERTIES MSVC_RUNTIME_LIBRARY "MultiThreaded" CXX_STANDARD 20 CXX_STANDARD_REQUIRED ON)
target_link_options(${EVAC_TEST_TARGET} PRIVATE "/PDBALTPATH:%_PDB%")

# Core story 63: <name>WeakSerialTest.exe (native/test/weakserial.tests.ps1, never packaged), a console program over the
# weak pointers' decision logic (weakserial.hpp, header-only, no UE4SS): acquire_serial with scripted slot readers,
# slot_live and resolve with UE 5.6's flags. The C runtime is linked in statically; it imports only Windows system libraries.
set(WEAKSERIAL_TEST_TARGET ${CORE_NAME}WeakSerialTest)
add_executable(${WEAKSERIAL_TEST_TARGET} weakserial_cli.cpp)
target_include_directories(${WEAKSERIAL_TEST_TARGET} PRIVATE .)
target_compile_options(${WEAKSERIAL_TEST_TARGET} PRIVATE /O2 /utf-8)
set_target_properties(${WEAKSERIAL_TEST_TARGET} PROPERTIES MSVC_RUNTIME_LIBRARY "MultiThreaded" CXX_STANDARD 20 CXX_STANDARD_REQUIRED ON)
target_link_options(${WEAKSERIAL_TEST_TARGET} PRIVATE "/PDBALTPATH:%_PDB%")

# Core story 58: <name>PadGlyphTest.exe (native/test/padglyph.tests.ps1, never packaged), a console program over the pad
# glyph code without Steam: "key <k>..." (the EXboxOrigin per hint key), "family <type>..." (the family per
# ESteamInputType) and "take --root <glyph root> --stage <folder> --path <absolute path>..." (the absolute-path take with
# containment, links, size and the PNG check). Windows system libraries and the static C runtime only.
set(PADGLYPH_TEST_TARGET ${CORE_NAME}PadGlyphTest)
add_executable(${PADGLYPH_TEST_TARGET} padglyph_cli.cpp ${PADGLYPH_SRC} ${IMAGE_SRC} stage/plan.cpp)
target_include_directories(${PADGLYPH_TEST_TARGET} PRIVATE . ${CMAKE_CURRENT_BINARY_DIR})
target_compile_definitions(${PADGLYPH_TEST_TARGET} PRIVATE UNICODE _UNICODE)
target_compile_options(${PADGLYPH_TEST_TARGET} PRIVATE /O2 /utf-8)
set_target_properties(${PADGLYPH_TEST_TARGET} PROPERTIES MSVC_RUNTIME_LIBRARY "MultiThreaded" CXX_STANDARD 20 CXX_STANDARD_REQUIRED ON)
target_link_libraries(${PADGLYPH_TEST_TARGET} PRIVATE CoreMinizMT bcrypt)
target_link_options(${PADGLYPH_TEST_TARGET} PRIVATE "/PDBALTPATH:%_PDB%")

# Game update V8.3.6 story 14: the minimap lookup's detour (minimap.cpp) uses PolyHook, which UE4SS's own CMake builds;
# UE4SS.dll doesn't export it, so core links its own copy (docs/cpp-mods.md).
# <name>MinimapTest.exe (native/test/minimap.tests.ps1, never packaged), a console program over the lookup's signature scan
# and the row validation (minimap/scan.hpp, minimap/row.hpp: header-only, no UE4SS): "scan <exe>" finds the lookup and its
# table in a game exe on disk, "level|picture|rect ..." run the registration's checks. The C runtime is linked in
# statically; it imports only Windows system libraries.
set(MINIMAP_TEST_TARGET ${CORE_NAME}MinimapTest)
add_executable(${MINIMAP_TEST_TARGET} minimap_cli.cpp)
target_include_directories(${MINIMAP_TEST_TARGET} PRIVATE .)
target_compile_options(${MINIMAP_TEST_TARGET} PRIVATE /O2 /utf-8)
set_target_properties(${MINIMAP_TEST_TARGET} PROPERTIES MSVC_RUNTIME_LIBRARY "MultiThreaded" CXX_STANDARD 20 CXX_STANDARD_REQUIRED ON)
target_link_options(${MINIMAP_TEST_TARGET} PRIVATE "/PDBALTPATH:%_PDB%")

# Core story 67: <name>ListDirTest.exe (native/test/listdir.tests.ps1, never packaged), a console program over the folder
# listing's pure helpers (listdir/dir.hpp): the name rule, the kinds, the Saved derivation and the capped, newest-first
# listing. Windows system libraries and the static C runtime only.
set(LISTDIR_TEST_TARGET ${CORE_NAME}ListDirTest)
add_executable(${LISTDIR_TEST_TARGET} listdir_cli.cpp ${LISTDIR_SRC})
target_include_directories(${LISTDIR_TEST_TARGET} PRIVATE .)
target_compile_definitions(${LISTDIR_TEST_TARGET} PRIVATE UNICODE _UNICODE)
target_compile_options(${LISTDIR_TEST_TARGET} PRIVATE /O2 /utf-8)
set_target_properties(${LISTDIR_TEST_TARGET} PROPERTIES MSVC_RUNTIME_LIBRARY "MultiThreaded" CXX_STANDARD 20 CXX_STANDARD_REQUIRED ON)
target_link_libraries(${LISTDIR_TEST_TARGET} PRIVATE shell32 ole32)
target_link_options(${LISTDIR_TEST_TARGET} PRIVATE "/PDBALTPATH:%_PDB%")
