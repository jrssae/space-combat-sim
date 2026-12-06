#!/bin/bash
# The exact Godot 4.7.2-stable builds (oscar, GCC 14.2, SCons 4.11 in a venv). Source: git clone --depth 1 --branch 4.7.2-stable.
# Every build: a template_release that can run a project folder (--path needs disable_path_overrides=no) with full LTO.
COMMON="platform=linuxbsd target=template_release arch=x86_64 production=yes lto=full disable_path_overrides=no progress=no -j14"
# The modules the game needs (src/, project.godot, addons and the .import files grepped; see the report, §6):
MODULES="modules_enabled_by_default=no module_gdscript_enabled=yes module_jolt_physics_enabled=yes module_godot_physics_2d_enabled=yes module_text_server_adv_enabled=yes module_freetype_enabled=yes module_msdfgen_enabled=yes module_glslang_enabled=yes module_regex_enabled=yes module_svg_enabled=yes module_webp_enabled=yes module_bcdec_enabled=yes"
# full_lto: every default module (what the official template has, plus --path).
scons $COMMON
# trim_lto: the trimmed set. Needs the native library built with godot/lazy-function-tables (gdext panics on missing classes).
scons $COMMON $MODULES
# trim_lto_tracy: + Tracy 0.15.0 (git clone --branch v0.15.0 https://github.com/wolfpld/tracy) as one shared client, with
# godot-4.7.2-tracy-shared-client.patch applied. Build the client first:
#   g++ -O2 -fPIC -shared -DTRACY_ENABLE -DTRACY_ON_DEMAND tracy/public/TracyClient.cpp -o bin/libTracyClient.so -lpthread -ldl
# and keep libTracyClient.so next to the Godot binary (rpath $ORIGIN).
scons $COMMON $MODULES profiler=tracy profiler_path=$PWD/tracy profiler_record_on_demand=yes profiler_tracy_shared_lib=$PWD/bin cppdefines=TRACY_ON_DEMAND
