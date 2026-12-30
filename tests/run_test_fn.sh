#!/bin/bash
# Processes Oolite data files after compilation

output_log() {
    if [[ -f "$1" ]]; then
        echo "--- Latest.log ---"
        cat "$1"
        echo "------------------------------"
    fi
}

run_test() {
    if python3 --version >/dev/null 2>&1; then
        local PYTHON_CMD="python3"
    elif python --version >/dev/null 2>&1; then
        local PYTHON_CMD="python"
    else
      echo "❌ Python executable not found!" >&2
      return 1
    fi

    local script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" &> /dev/null && pwd)
    pushd "$script_dir" >/dev/null || return 1

    local BUILD_TYPE="${1:-dev}"
    local TARGET_DIR=$(readlink -f "../build/meson_${BUILD_TYPE}/oolite.app")
    local COPIED_MESA_DLL=""

    cleanup_test() {
        local copied="${COPIED_MESA_DLL:-}"
        if [[ -n "$copied" && -f "$copied" ]]; then
            echo "🧹 Removing temporary Mesa driver at $copied"
            rm -f "$copied"
        fi
        popd >/dev/null || true
    }
    trap cleanup_test RETURN

    if [[ -v MINGW_PREFIX ]]; then
        local MESA_DLL="${MINGW_PREFIX}/bin/opengl32.dll"
        if [[ -f "$MESA_DLL" ]]; then
            echo "📦 Copying $MSYSTEM Mesa driver at $MESA_DLL"
            if cp "$MESA_DLL" "$TARGET_DIR/"; then
                COPIED_MESA_DLL="$TARGET_DIR/opengl32.dll"
            else
                echo "❌ Failed to copy Mesa driver from $MESA_DLL to $TARGET_DIR/" >&2
                return 1
            fi
        fi
    fi

    local TEST_OUTPUT="$TARGET_DIR/../test_output"
    rm -rf "$TEST_OUTPUT"
    mkdir -p "$TEST_OUTPUT"
    local OOLITE_LOG="$TEST_OUTPUT/Latest.log"

    local LAUNCH_PATH="$TARGET_DIR"
    if [[ "$(uname -s)" == "Darwin" ]]; then
        LAUNCH_PATH="$TARGET_DIR/Contents/MacOS/oolite"  # app bundle
    fi
    if ! $PYTHON_CMD launch_snapshot.py --path="$LAUNCH_PATH" --test_output="$TEST_OUTPUT"; then
        output_log "$OOLITE_LOG"
        echo "❌ Oolite test failed!" >&2
        echo "   If this is a windows build try creating a new release of the Windows dependencies in the GitHub UI here:" >&2
        echo "   https://github.com/OoliteProject/oolite_windeps_build/releases" >&2
        echo "   Then rerun this build." >&2
        return 1
    fi
    output_log "$OOLITE_LOG"

    echo "✅ Oolite test completed successfully"
}
