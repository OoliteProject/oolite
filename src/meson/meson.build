cc = meson.get_compiler('c')
ccid = cc.get_id()

if (host_os == 'windows' or host_os == 'cygwin')
    subdir('windows')
elif host_os == 'darwin'
    subdir('darwin')
else
    subdir('linux')
endif

if ccid == 'gcc'
    oolite_override_options += 'c_std=gnu99'
endif

# QuickJS-ng adds dependency('threads') (-pthread) to its link line, and every target
# that links it. The MinGW clang driver does not use -pthread when linking (cutils.h takes Win32
# threads under _WIN32), so each link printed "argument unused during compilation: '-pthread'".
# On Windows the threads dependency is the same compile flag without the unused link flag, so the
# objects and the links are unchanged and the driver has nothing to report.
if host_machine.system() == 'windows'
    meson.override_dependency('threads', declare_dependency(compile_args: ['-pthread']))
endif
oolite_dependencies += dependency(
    'quickjs-ng',
    version: '>=0.17.0',
    # No LTO for QuickJS: with clang on Windows (MSYS2), the static library's
    # LTO objects are archived without a symbol index, so linking fails.
    # Warning level 2 (QuickJS defaults to 3) leaves out -Wpedantic, which
    # clang uses to flag QuickJS's "return f();" in void functions.
    # QuickJS-ng is part of the game binary, so it is held to the same golden flag policy as
    # Oolite's own code (meson.build; tests/golden/check_build_flags.py): its dtoa/number code
    # produces floats that land in the dumps. Its own project() defaults to buildtype=release
    # (-O3), which the project-wide optimization=2 does not reach. Pass optimization=2 explicitly
    # so the last -O on each QuickJS compile line is the pinned level; b_ndebug=true keeps release
    # NDEBUG semantics.
    default_options: [
        'default_library=static',
        'libc=false',
        'b_lto=false',
        'warning_level=2',
        'buildtype=debugoptimized',
        'optimization=2',
        'b_ndebug=true',
    ],
)
oolite_dependencies += quickjs_dep
# Oolite's QuickJS-ng patch 0004 adds the function call hook the profiler uses
# to time JavaScript functions. A subproject checkout made before the patch was
# added lacks it. (Compiler checks can't use a subproject's dependency, so read
# its header.)
if import('fs').read(
    meson.project_source_root() / 'subprojects' / 'quickjs-ng' / 'quickjs.h',
).contains('JS_SetFunctionCallHook')
    add_project_arguments('-DOOJS_QUICKJS_CALL_HOOK=1', language: c_family)
else
    warning('subprojects/quickjs-ng predates Oolite\'s function call hook patch, so the profiler will time natives only. Run "meson subprojects update --reset quickjs-ng" and rebuild.')
endif

if get_option('b_lto')
    if ccid == 'clang'
        add_project_arguments('-flto=thin', language: c_family)
        oolite_link_args += ['-flto=thin']
        if host_os != 'darwin'
            oolite_link_args += ['-Wl,--thinlto-cache-dir=thinlto_cache']
        endif
    else
        add_project_arguments('-flto=auto', language: c_family)
        oolite_link_args += ['-flto=auto']
    endif
endif

if host_os != 'darwin'
    add_project_arguments(
        '-DGNUSTEP_BASE_LIBRARY=1',
        language: c_family,
    )
endif
add_project_arguments(
    '-fexceptions',
    '-fobjc-exceptions',
    language: 'objc',
)
add_project_arguments(
    '-fexceptions',
    '-fobjc-exceptions',
    language: 'objcpp',
)

if host_os == 'darwin'
    # Apple Foundation and the Apple Objective-C runtime (manual retain/release).
    add_project_arguments('-fblocks', language: 'objc')
elif ccid == 'clang'
    add_project_arguments(
        '-DGNUSTEP_RUNTIME=1',
        '-D_NONFRAGILE_ABI=1',
        '-fobjc-runtime=gnustep-2.2',
        '-fblocks',
        language: 'objc',
    )
    add_project_arguments(
        '-DGNUSTEP_RUNTIME=1',
        '-D_NONFRAGILE_ABI=1',
        '-fobjc-runtime=gnustep-2.2',
        '-fblocks',
        language: 'objcpp',
    )
else
    add_project_arguments(
        '-DGNU_RUNTIME=1',
        '-fconstant-string-class=NSConstantString',
        language: 'objc',
    )
endif
