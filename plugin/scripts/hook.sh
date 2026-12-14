#!/bin/bash
# Runs `heres hook` for a Claude Code hook event, with the event's JSON on stdin.
source "$(dirname -- "${BASH_SOURCE[0]}")/heres.sh"
exec_heres hook
