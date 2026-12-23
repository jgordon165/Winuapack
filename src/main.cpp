// Winuapack: runs Windows 3.1's Program Manager (PROGMAN.EXE, 1992) as a
// modern program. The 16-bit x86 code is recompiled to Lua at runtime
// (scripts/recomp/) and its calls into Windows are served by a Win16 layer
// written in Lua (scripts/win16/). This host provides memory, drawing,
// input, files and a Lua 5.4 VM. Nothing of the games or of Windows is compiled in or
// shipped: the games are read from the user's own copy.
//
// Usage: winuapack [--program <game>] [--data <folder with the games>] [--scale N] [--fullscreen]
//                     [--scripts <dir>] [--headless] [other options read by scripts/main.lua]

#include "embedded.h"
#include "host.h"

extern "C" {
#include "lauxlib.h"
#include "lua.h"
#include "lualib.h"
}

#include <SDL.h>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <string>

namespace fs = std::filesystem;

static int traceback(lua_State* L) {
    luaL_traceback(L, L, lua_tostring(L, 1), 1);
    return 1;
}

// Loads a built-in script as a chunk; LUA_ERRFILE when there is none.
static int loadEmbedded(lua_State* L, const std::string& name) {
    for (int i = 0; i < kEmbeddedCount; ++i)
        if (name == kEmbedded[i].name)
            return luaL_loadbuffer(L, reinterpret_cast<const char*>(kEmbedded[i].data),
                                   static_cast<size_t>(kEmbedded[i].size), ("@" + name).c_str());
    lua_pushstring(L, ("no built-in script " + name).c_str());
    return LUA_ERRFILE;
}
// package.searchers' for require("win16.user"): win16/user.lua or win16/user/init.lua
static int embeddedSearcher(lua_State* L) {
    std::string base = luaL_checkstring(L, 1);
    for (char& c : base) if (c == '.') c = '/';
    for (const char* tail : {".lua", "/init.lua"}) {
        const int rc = loadEmbedded(L, base + tail);
        if (rc == LUA_OK) return 1;
        if (rc != LUA_ERRFILE) return lua_error(L);
        lua_pop(L, 1);
    }
    lua_pushstring(L, ("no built-in script " + base).c_str());
    return 1;
}

int main(int argc, char** argv) {
    HostConfig cfg;
    std::string scripts;
    for (int i = 1; i < argc; ++i) {
        const std::string a = argv[i];
        if (a == "--headless") cfg.headless = true;
        else if (a == "--scripts" && i + 1 < argc) { scripts = argv[i + 1]; }
        else if (a == "--scale" && i + 1 < argc) { cfg.scale = std::atof(argv[i + 1]); }
        else if (a == "--fullscreen") cfg.fullscreen = true;
        cfg.args.push_back(a);
    }
    if (const char* env = std::getenv("WINUAPACK_SCRIPTS"); scripts.empty() && env) scripts = env;
    if (cfg.headless) {
        SDL_setenv("SDL_VIDEODRIVER", "dummy", 1);
        SDL_setenv("SDL_AUDIODRIVER", "dummy", 1);
    }
    if (SDL_Init(SDL_INIT_VIDEO | SDL_INIT_EVENTS | SDL_INIT_TIMER) != 0) {
        std::fprintf(stderr, "SDL_Init: %s\n", SDL_GetError());
        return 1;
    }
    lua_State* L = luaL_newstate();
    luaL_openlibs(L);
    openHostLibs(L, &cfg);
    // The scripts are built in; --scripts <folder> uses a folder of them instead.
    lua_getglobal(L, "package");
    if (scripts.empty()) {
        lua_getfield(L, -1, "searchers");
        lua_pushcfunction(L, embeddedSearcher);
        lua_rawseti(L, -2, 2);   // in place of the one that looks for files
        lua_pop(L, 1);
    } else {
        lua_pushstring(L, (scripts + "/?.lua;" + scripts + "/?/init.lua").c_str());
        lua_setfield(L, -2, "path");
        lua_pushstring(L, scripts.c_str());
        lua_setglobal(L, "SCRIPTS");
    }
    lua_pop(L, 1);

    int rc = 0;
    lua_pushcfunction(L, traceback);
    const int loaded = scripts.empty() ? loadEmbedded(L, "main.lua") : luaL_loadfile(L, (scripts + "/main.lua").c_str());
    if (loaded != LUA_OK || lua_pcall(L, 0, 1, -2) != LUA_OK) {
        const std::string msg = lua_tostring(L, -1) ? lua_tostring(L, -1) : "error";
        std::fprintf(stderr, "%s\n", msg.c_str());
        if (!cfg.headless)
            SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_ERROR, "Winuapack",
                                     (msg + "\n\nPlease report this at https://github.com/jgordon165/Winuapack/issues").c_str(),
                                     nullptr);
        rc = 1;
    } else if (lua_isinteger(L, -1)) {
        rc = static_cast<int>(lua_tointeger(L, -1));
    }
    lua_close(L);
    closeHost();
    SDL_Quit();
    return rc;
}
