// Core story 58: Steam Input through the game's loaded steam_api64.dll (steam_input.hpp has the rules).
#include "steam_input.hpp"

#include <excpt.h>

#include <cstdio>
#include <vector>

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <Windows.h>

namespace core_padglyph
{
    namespace
    {
        // The flat API (steam_api_flat.h, Steamworks 1.57), declared by hand.
        using FnSteamInput = void* (*)();
        using FnInit = bool (*)(void*, bool);
        using FnShutdown = bool (*)(void*);
        using FnRunFrame = void (*)(void*, bool);
        using FnGetConnected = int (*)(void*, InputHandle_t*);
        using FnGetType = int (*)(void*, InputHandle_t);
        using FnFromXbox = int (*)(void*, InputHandle_t, int);
        using FnGlyph = const char* (*)(void*, int, int, uint32_t);
        enum Slot { S_SteamInput, S_Init, S_Shutdown, S_RunFrame, S_Connected, S_Type, S_FromXbox, S_Glyph, S_Count };
        const char* const k_exports[S_Count] = {
            "SteamAPI_SteamInput_v006",
            "SteamAPI_ISteamInput_Init",
            "SteamAPI_ISteamInput_Shutdown",
            "SteamAPI_ISteamInput_RunFrame",
            "SteamAPI_ISteamInput_GetConnectedControllers",
            "SteamAPI_ISteamInput_GetInputTypeForHandle",
            "SteamAPI_ISteamInput_GetActionOriginFromXboxOrigin",
            "SteamAPI_ISteamInput_GetGlyphPNGForActionOrigin",
        };

        // ------------------------------------------------------------ SEH-guarded calls (plain values only)
        int keep(unsigned long code, unsigned long* out)
        {
            *out = code;
            return EXCEPTION_EXECUTE_HANDLER;
        }
        int seh_v006(FnSteamInput f, void** out, unsigned long* code)
        {
            __try
            {
                *out = f();
                return 1;
            }
            __except (keep(GetExceptionCode(), code))
            {
                return -1;
            }
        }
        int seh_init(FnInit f, void* si, bool* out, unsigned long* code)
        {
            __try
            {
                *out = f(si, true);
                return 1;
            }
            __except (keep(GetExceptionCode(), code))
            {
                return -1;
            }
        }
        int seh_shutdown(FnShutdown f, void* si, unsigned long* code)
        {
            __try
            {
                f(si);
                return 1;
            }
            __except (keep(GetExceptionCode(), code))
            {
                return -1;
            }
        }
        int seh_run_frame(FnRunFrame f, void* si, unsigned long* code)
        {
            __try
            {
                f(si, true);
                return 1;
            }
            __except (keep(GetExceptionCode(), code))
            {
                return -1;
            }
        }
        int seh_connected(FnGetConnected f, void* si, InputHandle_t* pads, int* n, unsigned long* code)
        {
            __try
            {
                *n = f(si, pads);
                return 1;
            }
            __except (keep(GetExceptionCode(), code))
            {
                return -1;
            }
        }
        int seh_type(FnGetType f, void* si, InputHandle_t h, int* out, unsigned long* code)
        {
            __try
            {
                *out = f(si, h);
                return 1;
            }
            __except (keep(GetExceptionCode(), code))
            {
                return -1;
            }
        }
        int seh_from_xbox(FnFromXbox f, void* si, InputHandle_t h, int xbox, int* out, unsigned long* code)
        {
            __try
            {
                *out = f(si, h, xbox);
                return 1;
            }
            __except (keep(GetExceptionCode(), code))
            {
                return -1;
            }
        }
        // Copies Steam's path into buf (cap bytes with the terminator). 1 = copied, 0 = null, 2 = longer than buf, -1 = fault.
        int seh_glyph(FnGlyph f, void* si, int origin, char* buf, size_t cap, unsigned long* code)
        {
            __try
            {
                const char* p = f(si, origin, k_ESteamInputGlyphSize_Medium, k_ESteamInputGlyphStyle_Light);
                buf[0] = 0;
                if (!p) return 0;
                size_t i = 0;
                for (; i + 1 < cap && p[i]; ++i) buf[i] = p[i];
                buf[i] = 0;
                return p[i] ? 2 : 1;
            }
            __except (keep(GetExceptionCode(), code))
            {
                return -1;
            }
        }

        std::string hex(unsigned long code)
        {
            char b[16];
            std::snprintf(b, sizeof b, "0x%08lX", code);
            return b;
        }

        std::wstring module_path(HMODULE m)
        {
            std::vector<wchar_t> buf(MAX_PATH);
            while (buf.size() <= 32768)
            {
                const DWORD n = GetModuleFileNameW(m, buf.data(), static_cast<DWORD>(buf.size()));
                if (n == 0) return {};
                if (n < buf.size()) return std::wstring(buf.data(), n);
                buf.resize(buf.size() * 2);
            }
            return {};
        }
    } // namespace

    int xbox_origin(std::string_view key)
    {
        if (key == "a") return k_EXboxOrigin_A;
        if (key == "b") return k_EXboxOrigin_B;
        if (key == "x") return k_EXboxOrigin_X;
        if (key == "y") return k_EXboxOrigin_Y;
        if (key == "lb") return k_EXboxOrigin_LeftBumper;
        if (key == "rb") return k_EXboxOrigin_RightBumper;
        if (key == "dpad") return k_EXboxOrigin_DPad_North;
        return -1;
    }

    const char* family_of(int t)
    {
        switch (t)
        {
        case k_ESteamInputType_XBox360Controller:
        case k_ESteamInputType_XBoxOneController:
            return "xbox";
        case k_ESteamInputType_PS3Controller:
        case k_ESteamInputType_PS4Controller:
        case k_ESteamInputType_PS5Controller:
            return "playstation";
        case k_ESteamInputType_SwitchProController:
        case k_ESteamInputType_SwitchJoyConPair:
        case k_ESteamInputType_SwitchJoyConSingle:
            return "switch";
        case k_ESteamInputType_SteamDeckController:
            return "steamdeck";
        case k_ESteamInputType_SteamController:
            return "steam";
        default:
            return "generic";
        }
    }

    std::wstring glyph_root_of(const std::wstring& client)
    {
        const size_t cut = client.find_last_of(L"\\/");
        if (cut == std::wstring::npos || cut == 0) return {};
        return client.substr(0, cut) + L"\\controller_base\\images\\api";
    }

    // Under m_mu.
    bool SteamInput::resolve(std::string& cause)
    {
        if (m_resolved)
        {
            cause = m_cause;
            return m_cause.empty();
        }
        m_resolved = true;
        HMODULE m = GetModuleHandleW(L"steam_api64.dll");
        if (!m)
        {
            m_cause = "steam_api64.dll is not loaded";
            cause = m_cause;
            return false;
        }
        for (int i = 0; i < S_Count; ++i)
        {
            m_fn[i] = reinterpret_cast<void*>(GetProcAddress(m, k_exports[i]));
            if (!m_fn[i])
            {
                m_cause = std::string{"steam_api64.dll has no "} + k_exports[i];
                cause = m_cause;
                return false;
            }
        }
        unsigned long code = 0;
        void* si = nullptr;
        if (seh_v006(reinterpret_cast<FnSteamInput>(m_fn[S_SteamInput]), &si, &code) < 0)
        {
            m_faulted = true;
            m_cause = "SteamAPI_SteamInput_v006 faulted (" + hex(code) + ")";
            cause = m_cause;
            return false;
        }
        if (!si)
        {
            m_cause = "SteamAPI_SteamInput_v006() returned null";
            cause = m_cause;
            return false;
        }
        m_si = si;
        if (HMODULE client = GetModuleHandleW(L"steamclient64.dll")) m_root = glyph_root_of(module_path(client));
        return true;
    }

    bool SteamInput::start(std::string& cause)
    {
        std::lock_guard g{m_mu};
        if (m_faulted)
        {
            cause = m_cause;
            return false;
        }
        if (!resolve(cause)) return false;
        if (m_inited) return true;
        if (m_tried_init)
        {
            cause = m_cause;
            return false;
        }
        m_tried_init = true;
        unsigned long code = 0;
        bool ok = false;
        if (seh_init(reinterpret_cast<FnInit>(m_fn[S_Init]), m_si, &ok, &code) < 0)
        {
            m_faulted = true;
            m_cause = "Init faulted (" + hex(code) + ")";
            cause = m_cause;
            return false;
        }
        if (!ok)
        {
            m_cause = "Init returned false";
            cause = m_cause;
            return false;
        }
        m_inited = true;
        return true;
    }

    void SteamInput::run_frame(uint64_t now_ms)
    {
        std::lock_guard g{m_mu};
        if (!m_inited || m_faulted) return;
        if (m_framed && now_ms - m_last_frame < k_run_frame_ms) return;
        m_framed = true;
        m_last_frame = now_ms;
        unsigned long code = 0;
        if (seh_run_frame(reinterpret_cast<FnRunFrame>(m_fn[S_RunFrame]), m_si, &code) < 0)
        {
            m_faulted = true;
            m_cause = "RunFrame faulted (" + hex(code) + ")";
        }
    }

    bool SteamInput::first_pad(InputHandle_t& handle, int& type, std::string& cause)
    {
        std::lock_guard g{m_mu};
        if (!m_inited || m_faulted)
        {
            cause = m_cause.empty() ? "steam input is not started" : m_cause;
            return false;
        }
        InputHandle_t pads[k_max_pads]{};
        int n = 0;
        unsigned long code = 0;
        if (seh_connected(reinterpret_cast<FnGetConnected>(m_fn[S_Connected]), m_si, pads, &n, &code) < 0)
        {
            m_faulted = true;
            m_cause = "GetConnectedControllers faulted (" + hex(code) + ")";
            cause = m_cause;
            return false;
        }
        if (n <= 0 || n > k_max_pads || pads[0] == 0)
        {
            cause = "no controller";
            return false;
        }
        int t = 0;
        if (seh_type(reinterpret_cast<FnGetType>(m_fn[S_Type]), m_si, pads[0], &t, &code) < 0)
        {
            m_faulted = true;
            m_cause = "GetInputTypeForHandle faulted (" + hex(code) + ")";
            cause = m_cause;
            return false;
        }
        handle = pads[0];
        type = t;
        return true;
    }

    bool SteamInput::glyph_path(InputHandle_t handle, int xbox, std::string& path, std::string& cause)
    {
        std::lock_guard g{m_mu};
        if (!m_inited || m_faulted)
        {
            cause = m_cause.empty() ? "steam input is not started" : m_cause;
            return false;
        }
        unsigned long code = 0;
        int origin = 0;
        if (seh_from_xbox(reinterpret_cast<FnFromXbox>(m_fn[S_FromXbox]), m_si, handle, xbox, &origin, &code) < 0)
        {
            m_faulted = true;
            m_cause = "GetActionOriginFromXboxOrigin faulted (" + hex(code) + ")";
            cause = m_cause;
            return false;
        }
        if (origin == k_EInputActionOrigin_None)
        {
            cause = "steam has no origin for it";
            return false;
        }
        char buf[2048];
        const int r = seh_glyph(reinterpret_cast<FnGlyph>(m_fn[S_Glyph]), m_si, origin, buf, sizeof buf, &code);
        if (r < 0)
        {
            m_faulted = true;
            m_cause = "GetGlyphPNGForActionOrigin faulted (" + hex(code) + ")";
            cause = m_cause;
            return false;
        }
        if (r == 2)
        {
            cause = "steam's path is too long";
            return false;
        }
        if (r == 0 || buf[0] == 0)
        {
            cause = "steam gave no path";
            return false;
        }
        path.assign(buf);
        return true;
    }

    std::wstring SteamInput::glyph_root()
    {
        std::lock_guard g{m_mu};
        return m_root;
    }

    bool SteamInput::started()
    {
        std::lock_guard g{m_mu};
        return m_inited && !m_faulted;
    }

    void SteamInput::shutdown()
    {
        try
        {
            std::lock_guard g{m_mu};
            if (!m_inited || m_faulted || !m_si) return;
            m_inited = false;
            unsigned long code = 0;
            seh_shutdown(reinterpret_cast<FnShutdown>(m_fn[S_Shutdown]), m_si, &code);
        }
        catch (...)
        {
        }
    }
} // namespace core_padglyph
