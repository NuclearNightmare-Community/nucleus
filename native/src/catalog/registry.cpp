// What core remembers in memory about the added catalogs (registry.hpp has the rules).
#include "registry.hpp"

namespace catalog::registry
{
    void Registry::record(const std::string& id, const std::string& outcome, const std::string& payload)
    {
        if (id.empty() || outcome == "error") return;
        std::shared_ptr<const Verified> v;
        if (outcome == "ok" || outcome == "unreachable")
        {
            json::Value p;
            std::string err;
            if (json::parse(payload, p, err, 64) && p.is_obj())
            {
                const json::Value* ix = p.get("index");
                const json::Value* rv = p.get("revoked");
                if (ix && ix->is_obj())
                {
                    auto nv = std::make_shared<Verified>();
                    nv->ix = *ix;
                    if (rv && rv->is_obj()) nv->rv = *rv;
                    v = std::move(nv);
                }
            }
        }
        m_status[id] = outcome == "ok" ? "ok" : outcome == "unreachable" ? "unreachable" : outcome == "re-keyed" ? "re-keyed" : "rejected";
        if (v) m_verified[id] = std::move(v);
        else m_verified.erase(id);
    }

    std::shared_ptr<const Verified> Registry::verified(const std::string& id) const
    {
        const auto it = m_verified.find(id);
        return it == m_verified.end() ? nullptr : it->second;
    }

    std::string Registry::status(const std::string& id) const
    {
        const auto it = m_status.find(id);
        return it == m_status.end() ? std::string{} : it->second;
    }

    void Registry::forget(const std::string& id)
    {
        m_verified.erase(id);
        m_status.erase(id);
    }

    std::string state_for(bool in_store, const std::string& status)
    {
        if (!in_store) return "removed";
        return status.empty() ? "unknown" : status;
    }

    bool updates_allowed(const std::string& state) { return state == "official" || state == "ok"; }
} // namespace catalog::registry
