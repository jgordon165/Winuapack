// The Lua scripts and fonts built into the program (tools/embed.cmake).
#pragma once

struct EmbeddedFile {
    const char* name;   // relative to scripts/: "win16/user.lua"
    const unsigned char* data;
    int size;
};
extern const EmbeddedFile kEmbedded[];
extern const int kEmbeddedCount;
