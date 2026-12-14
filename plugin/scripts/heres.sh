#!/bin/bash
# Defines exec_heres, which replaces the shell with the heres in the app holding this plugin, else the one on PATH.

exec_heres() {
    local folder helper
    folder="$(CDPATH= cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)" || exit 1
    helper="$folder/../../../Helpers/heres"
    if [ -f "$helper" ] && [ -x "$helper" ]; then
        exec "$helper" "$@"
    fi
    if command -v heres >/dev/null; then
        exec heres "$@"
    fi
    echo "Heres isn't in the app this plugin was installed from ($folder), and heres isn't on PATH." \
        "Open Heres and choose Connect to Claude, or reinstall the plugin." >&2
    exit 1
}
