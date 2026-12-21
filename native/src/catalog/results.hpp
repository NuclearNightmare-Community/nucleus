// Finished catalog jobs, kept until Lua polls them (architecture review 2026-12-20, story 78). Header-only and Lua-free,
// shared by core's DLL (catalog.cpp) and the test exe (catalog_cli.cpp -Results).
//
// Two bounded lists, so a burst of the one kind cannot push out the other: worker jobs (refresh, download, stage,
// unstage, preview, accept, added refresh), whose result is dropped only when it has been polled or, with the list over
// its cap and nothing polled, the oldest unpolled one (reported to the caller, who logs it once); and synchronous
// answers (a cached icon, a revoked version), of which the last few are kept. A job id below the next one that is in
// neither list was evicted, which is told apart from an id that never existed.
#pragma once

#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <deque>
#include <utility>

namespace catalog::results
{
    constexpr size_t k_sync_kept = 8;    // synchronous answers kept
    constexpr size_t k_worker_cap = 32;  // worker results kept (polled ones go first)

    template <class Job>
    class Results
    {
    public:
        struct Entry
        {
            Job job;
            bool polled = false;
        };
        struct Found
        {
            const Job* job = nullptr; // set: the result is held
            bool evicted = false;     // not held, but the id was issued (id < next)
        };

        // A synchronous answer.
        void add_sync(Job job)
        {
            sync_.push_back(Entry{std::move(job), false});
            while (sync_.size() > k_sync_kept) sync_.pop_front();
        }

        // A worker job's result. Returns true when a result nobody polled had to be dropped to stay within the cap.
        bool add_worker(Job job)
        {
            worker_.push_back(Entry{std::move(job), false});
            bool dropped_unpolled = false;
            while (worker_.size() > k_worker_cap)
            {
                auto it = std::find_if(worker_.begin(), worker_.end(), [](const Entry& e) { return e.polled; });
                if (it == worker_.end())
                {
                    it = worker_.begin();
                    dropped_unpolled = true;
                }
                worker_.erase(it);
            }
            return dropped_unpolled;
        }

        // The result of job `id` (marks a worker result polled); `next` is the next id to be issued.
        Found find(int64_t id, int64_t next)
        {
            for (auto& e : worker_)
            {
                if (e.job.id != id) continue;
                e.polled = true;
                return Found{&e.job, false};
            }
            for (const auto& e : sync_)
            {
                if (e.job.id == id) return Found{&e.job, false};
            }
            return Found{nullptr, id >= 1 && id < next};
        }

    private:
        std::deque<Entry> worker_;
        std::deque<Entry> sync_;
    };
} // namespace catalog::results
