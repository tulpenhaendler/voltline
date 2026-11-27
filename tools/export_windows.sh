#!/bin/sh
# Builds the Windows exe: build/windows/VOLTLINE.exe (single file, game data embedded).
#
#   tools/export_windows.sh [project_dir]
#
# Needs the Godot 4.7.2 Windows export templates (windows_release_x86_64.exe and
# windows_debug_x86_64.exe) in
#   ~/Library/Application Support/Godot/export_templates/4.7.2.stable/
# They come from Godot_v4.7.2-stable_export_templates.tpz on the Godot download page.
# The preset is "Windows Desktop" in export_presets.cfg.

GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
if [ -n "$1" ]; then PROJ="$1"; else PROJ="$(dirname "$0")/.."; fi
PROJ="$(cd "$PROJ" && pwd)" || exit 2
OUT="$PROJ/build/windows"
mkdir -p "$OUT" || exit 2
touch "$PROJ/build/.gdignore"          # keeps Godot from scanning the build folder
rm -f "$OUT/VOLTLINE.exe"
LOG="$(mktemp "${TMPDIR:-/tmp}/voltline-export.XXXXXX")" || exit 2
"$GODOT" --headless --path "$PROJ" --export-release "Windows Desktop" "$OUT/VOLTLINE.exe" >"$LOG" 2>&1
if [ ! -s "$OUT/VOLTLINE.exe" ] || grep -q -E 'SCRIPT ERROR|ERROR:' "$LOG"; then
	echo "export failed:" >&2
	grep -E 'SCRIPT ERROR|ERROR:|WARNING:' "$LOG" >&2
	rm -f "$LOG"
	exit 1
fi
rm -f "$LOG"
ls -l "$OUT/VOLTLINE.exe"
