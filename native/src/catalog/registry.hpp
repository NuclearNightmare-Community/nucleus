// What core remembers in memory about the catalogs the player added (catalogs-by-url story 4): each one's verified index
// and revoked list, and what its last refresh said. Pure C++ over the JSON reader, so core's DLL and the test exe (-Registry)
// build the same code. Not thread-safe: the caller (catalog.cpp) holds its lock.
//
// record(id, outcome, payload) after a refresh or an accept of the added catalog id (16 upper-case hex digits):
//   outcome ok, or unreachable whose payload still carries the last verified copy ("index"): the verified index and revoked
//     list are kept (the payload is the refresh payload added.hpp describes), status "ok" or "unreachable";
//   re-keyed: status "re-keyed", the index forgotten (CAP-2: its earlier copy is not used);
//   any other verdict (bad-signature, unknown-key, serial-rollback, schema-too-new, invalid-index, url-not-allowed, ...):
//     status "rejected", the index forgotten;
//   outcome "error" (a cancelled job or an unexpected failure, not a verdict on the catalog): nothing changes.
// forget(id) is what remove does. state_for gives the state installed() reports for a mod from catalog id.
#pragma once

#include <map>
#include <memory>
#include <optional>
#include <string>

#include "json.hpp"

namespace catalog::registry
{
    // One verified catalog: its index and its revoked list (when it has one).
    struct Verified
    {
        json::Value ix;
        std::optional<json::Value> rv;
    };

    class Registry
    {
      public:
        void record(const std::string& id, const std::string& outcome, const std::string& payload);
        std::shared_ptr<const Verified> verified(const std::string& id) const;
        // "ok", "unreachable", "re-keyed", "rejected", or "" when this session has not refreshed it.
        std::string status(const std::string& id) const;
        void forget(const std::string& id);
        const std::map<std::string, std::string>& statuses() const { return m_status; }

      private:
        std::map<std::string, std::shared_ptr<const Verified>> m_verified;
        std::map<std::string, std::string> m_status;
    };

    // The state of an added catalog for installed(): "removed" (not in the store any more), "unknown" (not refreshed this
    // session), else its status. The official catalog's state is "official" and never comes through here.
    std::string state_for(bool in_store, const std::string& status);
    // Updates, installs over and revocations may come from a catalog whose state is "official" or "ok".
    bool updates_allowed(const std::string& state);
} // namespace catalog::registry
