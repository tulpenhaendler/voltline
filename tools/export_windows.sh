#!/bin/sh
# Builds the Windows x86_64 exe: build/windows/VOLTLINE.exe (single file, game data embedded).
#
#   tools/export_windows.sh [project_dir]
#
# Wrapper around tools/export.sh kept for backwards compatibility.

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
exec "$SCRIPT_DIR/export.sh" windows "$@"
