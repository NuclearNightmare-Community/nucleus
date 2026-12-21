// The signed catalog in core's native part (Mod Manager v2 story 2): fetch and verify on one background worker, Lua
// gets results only. Natives (catalog.cpp), registered into every Lua state; none touches a UObject, so any thread may
// call them:
//   <Core>_CatalogRefresh()                 -> job | nil, "busy" | nil, "data folder unknown"
//   <Core>_CatalogDownload(id, version[, catalog]) -> job | nil, reason
//   <Core>_CatalogIcon(id, version[, catalog]) -> job | nil, reason   (Mod Manager v2 story 12: a version's icon PNG)
//   <Core>_CatalogPoll(job)                 -> "running" | "done", outcome, message, payloadJson | nil, "unknown job" | nil, "evicted"
//   <Core>_CatalogStage(id1, v1, c1, ..., idN, vN, cN) -> job | nil, reason   (Mod Manager v2 story 5; stage/install.hpp)
//   <Core>_CatalogUnstage(id, version[, catalog]) -> job | nil, reason   (Mod Manager v2 story 6; stage/install.hpp)
// Catalogs added by URL (catalogs-by-url story 3; catalog/added.hpp, catalog.cpp's header comment):
//   <Core>_CatalogList()                -> json text | nil, reason
//   <Core>_CatalogPreview(url)          -> job | nil, reason
//   <Core>_CatalogAccept(previewJob)    -> job | nil, reason
//   <Core>_CatalogRemove(id)            -> true | nil, reason
//   <Core>_CatalogRefresh([id])         -> job | nil, reason   (no id: the official catalog)
// Install, update and revoke by source catalog (catalogs-by-url story 4; stage/sources.hpp):
//   <Core>_CatalogInstalled()           -> json text | nil, reason   (the installed mods and the catalog each came from)
//   Download, Icon and Unstage take an optional catalog (3rd argument), Stage takes (id, version, catalog) triples.
// Names come from CORE_NAME; the rules, outcomes and payloads are in catalog.cpp's header comment.
#pragma once

#include <string>

#include "core_shared.hpp"

namespace core_native::catalog_natives
{
    extern const std::string g_fn_refresh;  // <Core>_CatalogRefresh
    extern const std::string g_fn_download; // <Core>_CatalogDownload
    extern const std::string g_fn_icon;     // <Core>_CatalogIcon
    extern const std::string g_fn_poll;     // <Core>_CatalogPoll
    extern const std::string g_fn_stage;    // <Core>_CatalogStage
    extern const std::string g_fn_unstage;  // <Core>_CatalogUnstage
    extern const std::string g_fn_list;     // <Core>_CatalogList
    extern const std::string g_fn_preview;  // <Core>_CatalogPreview
    extern const std::string g_fn_accept;   // <Core>_CatalogAccept
    extern const std::string g_fn_remove;   // <Core>_CatalogRemove
    extern const std::string g_fn_installed; // <Core>_CatalogInstalled

    int l_refresh(const Lua& lua);
    int l_download(const Lua& lua);
    int l_icon(const Lua& lua); // Mod Manager v2 story 12
    int l_poll(const Lua& lua);
    int l_stage(const Lua& lua);
    int l_unstage(const Lua& lua);
    int l_list(const Lua& lua);
    int l_preview(const Lua& lua);
    int l_accept(const Lua& lua);
    int l_remove(const Lua& lua);
    int l_installed(const Lua& lua);

    // Core's destructor: cancels the job in flight (closing its WinHTTP request aborts it) and joins the worker, so a
    // hot reload never unloads code the worker still runs. Never throws.
    void shutdown();
} // namespace core_native::catalog_natives
