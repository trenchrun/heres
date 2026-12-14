#!/bin/bash
# Runs `heres mcp`, the MCP server, over stdio.
source "$(dirname -- "${BASH_SOURCE[0]}")/heres.sh"
exec_heres mcp
