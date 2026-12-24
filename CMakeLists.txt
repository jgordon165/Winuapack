cmake_minimum_required(VERSION 3.20)
project(Winuapack VERSION 0.1.0 LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

option(WINUAPACK_TESTS "Build the test suite" ON)

# One static MSVC runtime for everything (SDL, Lua and the engine), so
# releases need no Visual C++ redistributable and nothing mismatches at link.
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")

include(FetchContent)

# ---- SDL2 (static) ---------------------------------------------------------
set(SDL_SHARED OFF CACHE BOOL "" FORCE)
set(SDL_STATIC ON  CACHE BOOL "" FORCE)
set(SDL_TEST   OFF CACHE BOOL "" FORCE)
FetchContent_Declare(SDL2
    GIT_REPOSITORY https://github.com/libsdl-org/SDL.git
    GIT_TAG        release-2.30.9
    GIT_SHALLOW    TRUE)
FetchContent_MakeAvailable(SDL2)

# ---- Lua 5.4 (built from source; upstream has no CMake) ---------------------
FetchContent_Declare(lua
    GIT_REPOSITORY https://github.com/lua/lua.git
    GIT_TAG        v5.4.7
    GIT_SHALLOW    TRUE)
FetchContent_MakeAvailable(lua)

file(GLOB LUA_SOURCES ${lua_SOURCE_DIR}/*.c)
list(FILTER LUA_SOURCES EXCLUDE REGEX ".*/(lua|luac|onelua|ltests)\\.c$")
add_library(lua_static STATIC ${LUA_SOURCES})
target_include_directories(lua_static PUBLIC ${lua_SOURCE_DIR})
set_target_properties(lua_static PROPERTIES LINKER_LANGUAGE C)
target_compile_options(lua_static PRIVATE $<IF:$<C_COMPILER_ID:MSVC>,/W0,-w>)   # third-party code
if(UNIX AND NOT APPLE)
    target_compile_definitions(lua_static PRIVATE LUA_USE_LINUX)
    target_link_libraries(lua_static PUBLIC m dl)
elseif(APPLE)
    target_compile_definitions(lua_static PRIVATE LUA_USE_MACOSX)
endif()

# ---- Warnings ----------------------------------------------------------------
function(winuapack_warnings target)
    if(MSVC)
        target_compile_options(${target} PRIVATE /W4 /permissive- /utf-8)
    else()
        target_compile_options(${target} PRIVATE -Wall -Wextra)
    endif()
endfunction()

# ---- File formats (no SDL; shared by the host and the tests) -----------------
# Setup-disk compression (SZDD/KWAJ), 16-bit Windows executables (NE),
# bitmaps (DIB, including the RLE startup logo) and raster fonts (.FNT).
add_library(winuapack_formats STATIC
    src/formats/binreader.cpp
    src/formats/ne.cpp
    src/formats/dib.cpp
    src/formats/fnt.cpp
    src/formats/expand.cpp)
target_include_directories(winuapack_formats PUBLIC src)
winuapack_warnings(winuapack_formats)

# ---- Host ------------------------------------------------------------------
# The scripts are built into the program: a game is one executable.
file(GLOB_RECURSE WINUAPACK_SCRIPTS CONFIGURE_DEPENDS scripts/*.lua scripts/*.fnt)
add_custom_command(
    OUTPUT ${CMAKE_BINARY_DIR}/embedded.cpp
    COMMAND ${CMAKE_COMMAND} -DSCRIPTS=${CMAKE_SOURCE_DIR}/scripts -DOUT=${CMAKE_BINARY_DIR}/embedded.cpp
            -P ${CMAKE_SOURCE_DIR}/tools/embed.cmake
    DEPENDS ${WINUAPACK_SCRIPTS} tools/embed.cmake
    COMMENT "Building the Lua scripts in")
add_executable(winuapack
    ${CMAKE_BINARY_DIR}/embedded.cpp
    src/main.cpp
    src/host.cpp
    src/audio.cpp
    src/fb.cpp)
target_include_directories(winuapack PRIVATE src)
target_link_libraries(winuapack PRIVATE winuapack_formats SDL2::SDL2-static SDL2::SDL2main lua_static)
winuapack_warnings(winuapack)
if(MSVC)
    target_compile_options(winuapack PRIVATE $<$<CONFIG:Release>:/Zi>)
    target_link_options(winuapack PRIVATE $<$<CONFIG:Release>:/DEBUG /OPT:REF /OPT:ICF>)
    set_target_properties(winuapack PROPERTIES WIN32_EXECUTABLE TRUE)
endif()
if(WIN32)
    target_link_libraries(winuapack PRIVATE shell32)
endif()
if(MINGW)
    target_link_options(winuapack PRIVATE -static)
    set_target_properties(winuapack PROPERTIES WIN32_EXECUTABLE TRUE)
endif()

# ---- Tests -------------------------------------------------------------------
# No Windows files are in the repository, so CI runs the data-free tests:
# the x86 recompiler and the x87 against hand-assembled code, the file
# formats, and a headless boot without games. Configure with the environment
# variable WINUAPACK_DATA=<folder with the games> to also play each one.
if(WINUAPACK_TESTS)
    enable_testing()
    add_executable(winuapack_tests tests/test_formats.cpp)
    target_link_libraries(winuapack_tests PRIVATE winuapack_formats)
    winuapack_warnings(winuapack_tests)
    add_test(NAME formats COMMAND winuapack_tests)

    add_test(NAME recomp COMMAND winuapack --headless
             --test ${CMAKE_SOURCE_DIR}/tests/lua/test_recomp.lua)
    add_test(NAME png COMMAND winuapack --headless
             --test ${CMAKE_SOURCE_DIR}/tests/lua/test_png.lua)
    add_test(NAME boot COMMAND winuapack --headless
             --data ${CMAKE_BINARY_DIR}/no-such-folder --exit-after 1500)
    if(DEFINED ENV{WINUAPACK_DATA})
        foreach(game GOLF TP TETRIS PIPE TUTSTOMB LIFEGEN SKI TETRAVEX TRIPEAKS BLAKJAK CHESS CHIPS JEZZBALL
                     POOL SCRABOUT VD_POKER)
            add_test(NAME game-${game} COMMAND winuapack --headless
                     --data $ENV{WINUAPACK_DATA} --home ${CMAKE_BINARY_DIR}/test-home/${game} --fresh
                     --program ${game} --test ${CMAKE_SOURCE_DIR}/tests/lua/test_game.lua)
        endforeach()
        add_test(NAME skifree-mouse COMMAND winuapack --headless --data $ENV{WINUAPACK_DATA}
                 --home ${CMAKE_BINARY_DIR}/test-home/skifree-mouse --fresh --program SKI
                 --test ${CMAKE_SOURCE_DIR}/tests/lua/test_skifree_mouse.lua)
        add_test(NAME launcher COMMAND winuapack --headless
                 --data $ENV{WINUAPACK_DATA} --home ${CMAKE_BINARY_DIR}/test-home/launcher --fresh
                 --test ${CMAKE_SOURCE_DIR}/tests/lua/test_launcher.lua)
    endif()
endif()

# ---- Install (packages) --------------------------------------------------------
install(TARGETS winuapack RUNTIME DESTINATION . COMPONENT game)
install(FILES README.md NOTICE.txt DESTINATION . COMPONENT game)
install(FILES data/README.txt DESTINATION data COMPONENT game)
