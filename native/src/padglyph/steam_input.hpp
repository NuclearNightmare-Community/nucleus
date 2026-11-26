// Core story 58: Steam Input, reached only through the game's already-loaded steam_api64.dll (Steamworks 1.57). No
// Steamworks headers or libraries: the flat-API exports are found with GetModuleHandleW + GetProcAddress and called through
// core's own minimal declarations below (an opaque ISteamInput*, InputHandle_t as uint64, enum values as plain integer
// constants with their public doc names). Never LoadLibrary (no second copy), never FreeLibrary. Windows and the C++
// library only (no UE4SS), so core's DLL (padglyph.cpp) and the console test exe (padglyph_cli.cpp) share the pure parts.
//
// The only ISteamInput calls core makes (story 58 "Never": no manifest, no action sets, no input reading, no device
// callbacks): Init(true) once per process, RunFrame (at most once per 100 ms), Shutdown (only if core called Init),
// GetConnectedControllers, GetInputTypeForHandle, GetActionOriginFromXboxOrigin and GetGlyphPNGForActionOrigin (medium,
// light). Every call runs under an SEH guard: a fault turns Steam Input off for the session with its cause.
// Callers hold the game thread (padglyph.cpp: require_game_thread); the mutex covers the unloading thread (shutdown()).
#pragma once

#include <cstdint>
#include <mutex>
#include <string>
#include <string_view>

namespace core_padglyph
{
    using InputHandle_t = uint64_t;
    constexpr int k_max_pads = 16; // STEAM_INPUT_MAX_COUNT

    // EXboxOrigin (isteaminput.h), the values core's hint keys map to.
    constexpr int k_EXboxOrigin_A = 0;
    constexpr int k_EXboxOrigin_B = 1;
    constexpr int k_EXboxOrigin_X = 2;
    constexpr int k_EXboxOrigin_Y = 3;
    constexpr int k_EXboxOrigin_LeftBumper = 4;
    constexpr int k_EXboxOrigin_RightBumper = 5;
    constexpr int k_EXboxOrigin_DPad_North = 24; // the d-pad glyph

    // ESteamInputType.
    constexpr int k_ESteamInputType_Unknown = 0;
    constexpr int k_ESteamInputType_SteamController = 1;
    constexpr int k_ESteamInputType_XBox360Controller = 2;
    constexpr int k_ESteamInputType_XBoxOneController = 3;
    constexpr int k_ESteamInputType_GenericGamepad = 4;
    constexpr int k_ESteamInputType_PS4Controller = 5;
    constexpr int k_ESteamInputType_SwitchJoyConPair = 8;
    constexpr int k_ESteamInputType_SwitchJoyConSingle = 9;
    constexpr int k_ESteamInputType_SwitchProController = 10;
    constexpr int k_ESteamInputType_PS3Controller = 12;
    constexpr int k_ESteamInputType_PS5Controller = 13;
    constexpr int k_ESteamInputType_SteamDeckController = 14;

    constexpr int k_ESteamInputGlyphSize_Medium = 1;
    constexpr uint32_t k_ESteamInputGlyphStyle_Light = 0x01;
    constexpr int k_EInputActionOrigin_None = 0;

    // Bounds for Steam's glyph PNG (core_image::take): 1..256 px, at most 262144 bytes.
    constexpr uint32_t k_glyph_min_px = 1;
    constexpr uint32_t k_glyph_max_px = 256;
    constexpr uint64_t k_glyph_max_bytes = 262144;
    constexpr uint64_t k_run_frame_ms = 100;

    // The keys a hint names, in the error text's order.
    constexpr const char* k_keys = "a b x y lb rb dpad";
    // A hint key -> its EXboxOrigin; -1 for anything else (exact, lower case).
    int xbox_origin(std::string_view key);
    // ESteamInputType -> the family: xbox (360, One), playstation (PS3, PS4, PS5), switch (Pro, JoyCons), steamdeck, steam
    // (the Steam Controller), generic (anything else). Static strings.
    const char* family_of(int input_type);
    // <dir>\controller_base\images\api for a steamclient64.dll path (<dir>\steamclient64.dll); empty when it has no folder.
    std::wstring glyph_root_of(const std::wstring& steamclient_path);

    class SteamInput
    {
      public:
        // Resolves the exports and starts Steam Input once per process (Init(true)). true: started; false: cause (the same
        // text for the same cause, so a caller can log each cause once).
        bool start(std::string& cause);
        // RunFrame when at least k_run_frame_ms passed since the last one (now_ms: a monotonic clock).
        void run_frame(uint64_t now_ms);
        // The first connected pad: its handle and ESteamInputType. false: cause ("no controller", or a fault).
        bool first_pad(InputHandle_t& handle, int& type, std::string& cause);
        // Steam's glyph PNG path (UTF-8, as Steam gives it) for a Xbox origin on pad handle (medium, light). false: cause.
        bool glyph_path(InputHandle_t handle, int xbox_origin, std::string& path, std::string& cause);
        // <Steam>\controller_base\images\api (from the loaded steamclient64.dll); empty when unknown.
        std::wstring glyph_root();
        // Shutdown, only if core called Init (and nothing faulted). Never throws; any thread.
        void shutdown();
        bool started();

      private:
        bool resolve(std::string& cause);
        std::mutex m_mu;
        bool m_resolved = false, m_inited = false, m_tried_init = false, m_faulted = false;
        std::string m_cause;
        std::wstring m_root;
        uint64_t m_last_frame = 0;
        bool m_framed = false;
        void* m_si = nullptr;
        void* m_fn[8]{};
    };
} // namespace core_padglyph
