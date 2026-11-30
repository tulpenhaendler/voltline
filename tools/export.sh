#!/bin/sh
# Export VOLTLINE release binaries for one target or all targets.
#
#   tools/export.sh <target> [project_dir]
#
# Targets:
#   windows         Windows x86_64  -> build/windows/VOLTLINE.exe
#   windows-arm64   Windows arm64   -> build/windows-arm64/VOLTLINE.exe
#   linux           Linux x86_64    -> build/linux/VOLTLINE.x86_64
#   linux-arm64     Linux arm64     -> build/linux-arm64/VOLTLINE.arm64
#   macos           macOS universal -> build/macos/VOLTLINE.app (on macOS)
#                                      build/macos/VOLTLINE-macos.zip (cross-export)
#   all             All five targets above
#
# Environment:
#   GODOT           Path to Godot 4.7.2 editor binary.
#                   Defaults to /Applications/Godot.app/Contents/MacOS/Godot,
#                   then falls back to godot / godot4 on PATH.

set -eu

usage() {
	echo "usage: $0 <windows|windows-arm64|linux|linux-arm64|macos|all> [project_dir]" >&2
	exit 2
}

if [ $# -lt 1 ]; then
	usage
fi

TARGET="$1"
if [ $# -ge 2 ] && [ -n "$2" ]; then
	PROJ="$2"
else
	PROJ="$(dirname "$0")/.."
fi

if [ ! -f "$PROJ/project.godot" ]; then
	echo "export.sh: no project.godot in '$PROJ'" >&2
	exit 2
fi
PROJ="$(cd "$PROJ" && pwd)"

if [ -n "${GODOT:-}" ]; then
	GODOT_BIN="$GODOT"
elif [ -x "/Applications/Godot.app/Contents/MacOS/Godot" ]; then
	GODOT_BIN="/Applications/Godot.app/Contents/MacOS/Godot"
elif command -v godot >/dev/null 2>&1; then
	GODOT_BIN="$(command -v godot)"
elif command -v godot4 >/dev/null 2>&1; then
	GODOT_BIN="$(command -v godot4)"
else
	echo "export.sh: Godot binary not found (set GODOT=/path/to/godot)" >&2
	exit 2
fi

if [ ! -x "$GODOT_BIN" ]; then
	echo "export.sh: Godot binary is not executable: $GODOT_BIN" >&2
	exit 2
fi

mkdir -p "$PROJ/build"
touch "$PROJ/build/.gdignore"

ensure_import() {
	if [ -f "$PROJ/.godot/global_script_class_cache.cfg" ]; then
		return 0
	fi
	LOG="$(mktemp "${TMPDIR:-/tmp}/voltline-import.XXXXXX")"
	rc=0
	"$GODOT_BIN" --headless --path "$PROJ" --import >"$LOG" 2>&1 || rc=$?
	if [ "$rc" -ne 0 ] || grep -Eq 'SCRIPT ERROR|ERROR:' "$LOG"; then
		echo "export.sh: project import failed (exit $rc):" >&2
		grep -E 'SCRIPT ERROR|ERROR:|WARNING:' "$LOG" >&2 || cat "$LOG" >&2
		rm -f "$LOG"
		exit 1
	fi
	rm -f "$LOG"
}

export_one() {
	preset="$1"
	out_path="$2"
	is_dir="${3:-0}"
	is_exec="${4:-0}"

	out_dir="$(dirname "$out_path")"
	mkdir -p "$out_dir"
	rm -rf "$out_path"

	LOG="$(mktemp "${TMPDIR:-/tmp}/voltline-export.XXXXXX")"
	rc=0
	"$GODOT_BIN" --headless --path "$PROJ" --export-release "$preset" "$out_path" >"$LOG" 2>&1 || rc=$?

	missing=0
	if [ "$is_dir" -eq 1 ]; then
		[ -d "$out_path" ] || missing=1
	else
		[ -s "$out_path" ] || missing=1
	fi

	if [ "$rc" -ne 0 ] || [ "$missing" -ne 0 ] || grep -Eq 'SCRIPT ERROR|ERROR:' "$LOG"; then
		echo "export.sh: export failed for preset '$preset' (exit $rc):" >&2
		grep -E 'SCRIPT ERROR|ERROR:|WARNING:' "$LOG" >&2 || tail -n 40 "$LOG" >&2
		rm -f "$LOG"
		exit 1
	fi
	rm -f "$LOG"

	if [ "$is_exec" -eq 1 ] && [ -f "$out_path" ]; then
		chmod 755 "$out_path"
	fi

	if [ "$is_dir" -eq 1 ]; then
		du -sh "$out_path"
	else
		ls -lh "$out_path"
	fi
}

run_target() {
	case "$1" in
		windows)
			export_one "Windows Desktop" "$PROJ/build/windows/VOLTLINE.exe" 0 0
			;;
		windows-arm64)
			export_one "Windows arm64" "$PROJ/build/windows-arm64/VOLTLINE.exe" 0 0
			;;
		linux)
			export_one "Linux" "$PROJ/build/linux/VOLTLINE.x86_64" 0 1
			;;
		linux-arm64)
			export_one "Linux arm64" "$PROJ/build/linux-arm64/VOLTLINE.arm64" 0 1
			;;
		macos)
			if [ "$(uname -s)" = "Darwin" ]; then
				export_one "macOS" "$PROJ/build/macos/VOLTLINE.app" 1 0
			else
				export_one "macOS" "$PROJ/build/macos/VOLTLINE-macos.zip" 0 0
			fi
			;;
		*)
			usage
			;;
	esac
}

ensure_import

if [ "$TARGET" = "all" ]; then
	for t in windows windows-arm64 linux linux-arm64 macos; do
		run_target "$t"
	done
else
	run_target "$TARGET"
fi
