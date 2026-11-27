#!/bin/sh
# VOLTLINE test runner.
#
#   tools/test.sh [project_dir] [filter]
#
#   project_dir  Godot project to test (default: the directory above tools/).
#                Pass the path of a private copy to test that copy.
#   filter       optional: only run tests whose file name contains this text,
#                e.g. "core", "kart_", "test_level_layout".
#
# Runs `--headless --import` (refreshes the class_name cache), then every
# tests/test_*.gd headless, one process each. A test passes when it exits 0, prints
# "TEST <name>: PASS", prints no "TEST <name>: FAIL", and no output line contains
# SCRIPT ERROR, ERROR: or WARNING:. The import step is held to the same log rule.
# Exit status: 0 = everything green, 1 = something failed, 2 = bad usage.
#
# Environment: GODOT (binary), TEST_TIMEOUT (seconds per test, default 180).

GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
TEST_TIMEOUT="${TEST_TIMEOUT:-180}"
BAD='SCRIPT ERROR|ERROR:|WARNING:'

if [ -n "$1" ]; then
	PROJ="$1"
else
	PROJ="$(dirname "$0")/.."
fi
if [ ! -f "$PROJ/project.godot" ]; then
	echo "test.sh: no project.godot in '$PROJ'" >&2
	exit 2
fi
PROJ="$(cd "$PROJ" && pwd)"
FILTER="$2"

if [ ! -x "$GODOT" ]; then
	echo "test.sh: Godot binary not found at $GODOT (set GODOT=...)" >&2
	exit 2
fi

LOG="$(mktemp -d "${TMPDIR:-/tmp}/voltline-test.XXXXXX")" || exit 2
trap 'rm -rf "$LOG"' EXIT

# run "$@" with output to $1. Returns the command's exit status, 142 if it ran past
# TEST_TIMEOUT, or 143 if it logged a SCRIPT ERROR and then did not quit by itself
# (a script error inside _initialize() skips the quit() call, so the test would
# otherwise sit there until the timeout).
run_limited() {
	out="$1"
	shift
	"$@" >"$out" 2>&1 &
	pid=$!
	ticks=0
	limit=$((TEST_TIMEOUT * 5))
	grace=-1
	verdict=""
	while kill -0 "$pid" 2>/dev/null; do
		sleep 0.2
		ticks=$((ticks + 1))
		if [ $ticks -ge $limit ]; then
			verdict=142
			break
		fi
		if [ $grace -lt 0 ]; then
			if grep -q 'SCRIPT ERROR' "$out" 2>/dev/null; then
				grace=$((ticks + 10))
			fi
		elif [ $ticks -ge $grace ]; then
			verdict=143
			break
		fi
	done
	if [ -n "$verdict" ]; then
		kill -9 "$pid" 2>/dev/null
		wait "$pid" 2>/dev/null
		return $verdict
	fi
	wait "$pid"
}

failed=0
passed=0
failed_names=""

echo "== VOLTLINE tests: $PROJ"

run_limited "$LOG/import.log" "$GODOT" --headless --path "$PROJ" --import 2>/dev/null
import_rc=$?
if [ $import_rc -ne 0 ] || grep -Eq "$BAD" "$LOG/import.log"; then
	echo "FAIL  import (exit $import_rc)"
	grep -E "$BAD" "$LOG/import.log" | head -20 | sed 's/^/        /'
	failed=$((failed + 1))
	failed_names="$failed_names import"
else
	echo "ok    import"
fi

found=0
for f in "$PROJ"/tests/test_*.gd; do
	[ -f "$f" ] || continue
	name="$(basename "$f" .gd)"
	if [ -n "$FILTER" ]; then
		case "$name" in
			*"$FILTER"*) ;;
			*) continue ;;
		esac
	fi
	found=$((found + 1))
	out="$LOG/$name.log"
	start=$(date +%s)
	run_limited "$out" "$GODOT" --headless --path "$PROJ" --script "res://tests/$name.gd" 2>/dev/null
	rc=$?
	secs=$(( $(date +%s) - start ))
	why=""
	if [ $rc -eq 142 ]; then
		why="timed out after ${TEST_TIMEOUT}s"
	elif [ $rc -eq 143 ]; then
		why="script error, and the test never called quit()"
	elif [ $rc -ne 0 ]; then
		why="exit code $rc"
	elif grep -Eq '^TEST .*: FAIL' "$out"; then
		why="reported FAIL"
	elif ! grep -Eq '^TEST .*: PASS' "$out"; then
		why="never printed TEST <name>: PASS"
	elif grep -Eq "$BAD" "$out"; then
		why="error or warning in the log"
	fi
	if [ -z "$why" ]; then
		passed=$((passed + 1))
		echo "ok    $name (${secs}s)"
	else
		failed=$((failed + 1))
		failed_names="$failed_names $name"
		echo "FAIL  $name (${secs}s): $why"
		grep -E "^TEST |$BAD" "$out" | head -30 | sed 's/^/        /'
	fi
done

if [ $found -eq 0 ]; then
	echo "test.sh: no tests matched (tests/test_*${FILTER}*.gd)" >&2
	failed=$((failed + 1))
fi

echo "== $passed passed, $failed failed"
if [ $failed -ne 0 ]; then
	echo "== failed:$failed_names"
	exit 1
fi
exit 0
