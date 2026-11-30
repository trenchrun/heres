#!/bin/bash

# Serves web/ on 127.0.0.1 for mock mode: the web UI in a browser, on recorded fixtures.
# Usage: scripts/dev.sh [port], 8765 by default.
set -euo pipefail

port=${1:-8765}
if [[ ! "$port" =~ ^[0-9]+$ ]]; then
	echo "Usage: scripts/dev.sh [port]" >&2
	exit 1
fi

root=$(cd "$(dirname "$0")/.." && pwd)
echo "http://127.0.0.1:$port/index.html?mock"
exec python3 -m http.server "$port" --bind 127.0.0.1 --directory "$root/web"
