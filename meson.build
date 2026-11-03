project(
    'oolite',
    ['c', 'cpp', 'objc', 'objcpp'],
    meson_version: '>= 1.4.0',
    version: run_command(
        'bash',
        files('ShellScripts/common/get_version.sh'),
        meson.project_build_root(),
        check: true,
    ).stdout().strip(),
    default_options: [
        'optimization=0',
        'debug=true',
        'b_ndebug=true',
        # Always use the bundled, patched QuickJS-ng (see subprojects/quickjs-ng.wrap):
        # an unpatched system build breaks OXPs that rely on SpiderMonkey behaviour.
        'force_fallback_for=quickjs-ng',
    ],
)

host_os = host_machine.system()
c_family = ['c', 'cpp', 'objc', 'objcpp']

version_string = meson.project_version()
cat_cmd = find_program('cat', required: true)
version_file = meson.project_build_root() / '.meson_version'
cat_result = run_command(cat_cmd, version_file, check: true)
version_vars = {}
file_contents = cat_result.stdout().strip()

foreach line : file_contents.split('\n')
    parts = line.split('=')
    key = parts[0].strip()
    value = parts[1].strip('"\' ')
    version_vars += { key : value }
endforeach
add_project_arguments(
    '-DOO_VERSION_FULL="@0@"'.format(version_string),
    '-DOO_BUILD_DATE="@0@"'.format(version_vars.get('app_date', '')),
    '-DOO_BUILDER="@0@"'.format(version_vars.get('builder', '')),
    language: c_family,
)

is_debug = get_option('oo_debug')

if is_debug
    add_project_arguments(
        '-DDEBUG',
        '-DOO_DEBUG',
        language: c_family,
    )
endif
if get_option('dev_release')
    add_project_arguments('-DDEV_RELEASE', language: c_family)
endif
if get_option('oo_check_gl_heavy')
    add_project_arguments('-DOO_CHECK_GL_HEAVY=1', language: c_family)
endif
if get_option('oo_debug_monitor_enabled')
    add_project_arguments('-DOO_DEBUG_MONITOR_ENABLED=1', language: c_family)
endif
if get_option('oo_oxp_verifier_enabled')
    add_project_arguments('-DOO_OXP_VERIFIER_ENABLED=1', language: c_family)
endif
if get_option('oo_localization_tools')
    add_project_arguments('-DOO_LOCALIZATION_TOOLS=1', language: c_family)
endif
if get_option('debug_graphviz')
    add_project_arguments('-DDEBUG_GRAPHVIZ=1', language: c_family)
endif
if get_option('oo_fov_inflight_control_enabled')
    add_project_arguments('-DOO_FOV_INFLIGHT_CONTROL_ENABLED=1', language: c_family)
endif

# FLOATING-POINT CONTRACTION IS OFF FOR EVERY BUILD (decision 11).
#
# clang's default is -ffp-contract=on, which lets it fuse `a*b + c` into a single FMA
# instruction. FMA rounds ONCE instead of twice, so the fused and unfused forms give
# genuinely different doubles - measured on this toolchain (clang 22.1.8, ucrt64) with
# a=0.1, b=0.3, c=-0.03 read from argv so nothing is constant-folded:
#   -ffp-contract=off   0 vfmadd in the asm, result 0
#   -ffp-contract=fast  2 vfmadd in the asm, result 1.665334536937734749e-18
# Whether the fusion happens is a function of the target's instruction set and of what the
# optimiser felt like doing, i.e. of the machine and the compiler version - exactly the
# variation a cross-platform golden must not inherit.
#
# This pin is the FIRST line of defence; float quantisation in the dump (dump_state.js
# QUANT_DECIMALS) is the second. They are coupled on purpose: the pin removes the large,
# structural discrepancies that no sane quantisation could absorb, so the quantisation only
# has to absorb ordinary last-bit noise. See tests/golden/GOLDEN_STORAGE.md.
#
# It is applied UNCONDITIONALLY, not only for golden builds: a flag that is only on in one
# configuration is a flag whose absence nobody notices.
add_project_arguments('-ffp-contract=off', language: c_family)

if get_option('no_shaders')
    add_project_arguments('-DNO_SHADERS=1', language: c_family)
endif

gnustep_folder = ''  # Not needed for Windows
subdir('src')

if get_option('quickjs_poc')
    subdir('src/Core/Scripting/poc')
endif
