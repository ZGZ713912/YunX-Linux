#!/usr/bin/env bash
set -euo pipefail

image=$(realpath -- "${1:?Usage: smoke-test.sh path/to/YunX-Desktop.AppImage}")
work=$(mktemp -d)
export YUNX_DESKTOP_DATA_DIR="$work/data"
export JDK_JAVA_OPTIONS="-Djava.util.prefs.userRoot=$work/prefs"
export YUNXPC_RENDER_API=SOFTWARE

pid=
cleanup() {
    if [[ -n $pid ]]; then
        # setsid gives the GUI, the AppImage runtime and Chromium an isolated process group.
        kill -TERM -- "-$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
    fi
    # Chromium descendants may still be flushing the profile after the launcher exits.
    for ((attempt = 0; attempt < 5; attempt++)); do
        if rm -rf -- "$work" 2>/dev/null; then return 0; fi
        sleep 1
    done
    printf 'Warning: could not clean up %s\n' "$work" >&2
    return 0
}
trap cleanup EXIT

setsid "$image" --appimage-extract-and-run >"$work/startup.log" 2>&1 &
pid=$!
for ((i = 0; i < 90; i++)); do
    if xdotool search --onlyvisible --name 'YunX-Desktop$' >/dev/null 2>&1 &&
        grep -q 'JCEF initialized' "$work/startup.log" &&
        [[ -s $YUNX_DESKTOP_DATA_DIR/yunx.db ]]; then
        echo 'Verified: AppImage window, SQLite database and embedded Chromium initialization.'
        exit 0
    fi
    kill -0 "$pid" 2>/dev/null || break
    sleep 1
done
cat "$work/startup.log" >&2
if [[ -f $YUNX_DESKTOP_DATA_DIR/files/jcef.log ]]; then
    cat "$YUNX_DESKTOP_DATA_DIR/files/jcef.log" >&2
fi
exit 1
