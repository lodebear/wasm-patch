#!/usr/bin/env bash
# Smoke test for the WASI patch component under the wasmtime CLI.
#
# Applies small patches to files in a temporary directory and compares the
# messages, the exit status and the files that remain.
#
# Environment:
#   PATCH_WASM  component to test (default: build-wasip2/src/patch)
#   WASMTIME    wasmtime CLI (default: wasmtime on PATH)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PATCH_WASM="$(realpath "${PATCH_WASM:-$ROOT/build-wasip2/src/patch}")"
WASMTIME="${WASMTIME:-wasmtime}"

command -v "$WASMTIME" >/dev/null || { echo "Missing $WASMTIME"; exit 1; }
[[ -f "$PATCH_WASM" ]] || { echo "Missing $PATCH_WASM; run ./build-patch-wasi.sh"; exit 1; }

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
mkdir "$T/work" "$T/tmp"
cd "$T/work"

failures=0
pass() { echo "PASS $*"; }
fail() { echo "FAIL $*"; failures=$((failures + 1)); }

# The guest gets its own /tmp, so that the test can look for files that stay
# there. The time limit turns a hang into a failed check.
patch_wasm() { timeout 60 "$WASMTIME" run --dir . --dir "$T/tmp::/tmp" "$PATCH_WASM" "$@"; }

# same NAME ACTUAL EXPECTED
same() {
  if [[ "$2" == "$3" ]]; then pass "$1"; else fail "$1: got '$2', want '$3'"; fi
}

# check NAME STATUS OUTPUT ARGUMENT... : run patch and compare status and stdout.
# The error output stays in $T/err.
check() {
  local name="$1" want="status $2: $3" status=0 out
  shift 3
  out="$(patch_wasm "$@" 2>"$T/err")" || status=$?
  same "$name" "status $status: $out" "$want"
}

# Start again with the original files.
reset() {
  rm -rf ./*
  mkdir -p src/lib docs
  printf '%s\n' one two three four five six seven eight nine ten >a.txt
  printf 'int a;\nint b;\nint c;\n' >src/lib/util.c
  printf 'old\n' >docs/old.txt
}

cat >"$T/multi.diff" <<'EOF'
--- a/a.txt
+++ b/a.txt
@@ -1,3 +1,3 @@
 one
-two
+2
 three
--- a/src/lib/util.c
+++ b/src/lib/util.c
@@ -1,3 +1,4 @@
 int a;
-int b;
+long b;
 int c;
+int d;
EOF
cat >"$T/git.diff" <<'EOF'
diff --git a/a.txt b/list/b.txt
old mode 100644
new mode 100755
similarity index 90%
rename from a.txt
rename to list/b.txt
--- a/a.txt
+++ b/list/b.txt
@@ -8,3 +8,3 @@ seven
 eight
-nine
+9
 ten
diff --git a/docs/old.txt b/docs/old.txt
deleted file mode 100644
--- a/docs/old.txt
+++ /dev/null
@@ -1 +0,0 @@
-old
diff --git a/tools/new.sh b/tools/new.sh
new file mode 100755
--- /dev/null
+++ b/tools/new.sh
@@ -0,0 +1 @@
+echo new
EOF
cat >"$T/context.diff" <<'EOF'
*** a.txt	2026-01-01 00:00:00.000000000 +0000
--- a.txt	2026-01-02 00:00:00.000000000 +0000
***************
*** 1,3 ****
  one
! two
  three
--- 1,3 ----
  one
! 2
  three
EOF
# The line number is wrong, and the first context line does not match.
cat >"$T/inexact.diff" <<'EOF'
--- a/a.txt
+++ b/a.txt
@@ -5,5 +5,5 @@
 THREE
 four
 five
-six
+6
 seven
EOF
cat >"$T/fail.diff" <<'EOF'
--- a/a.txt
+++ b/a.txt
@@ -1,3 +1,3 @@
 one
-TWO
+2
 three
@@ -8,3 +8,3 @@
 eight
-nine
+9
 ten
EOF
printf '2c\n2\n.\n' >"$T/ed.diff"

reset
check "several files in sub-directories" 0 $'patching file a.txt\npatching file src/lib/util.c' -p1 <"$T/multi.diff"
same "patched files" "$(sed -n 2p a.txt; cat src/lib/util.c)" $'2\nint a;\nlong b;\nint c;\nint d;'
check "reverse" 0 $'patching file a.txt\npatching file src/lib/util.c' -R -p1 <"$T/multi.diff"
same "original files" "$(sed -n 2p a.txt; cat src/lib/util.c)" $'two\nint a;\nint b;\nint c;'
check "dry run" 0 $'checking file a.txt\nchecking file src/lib/util.c' --dry-run -p1 <"$T/multi.diff"
same "no change after a dry run" "$(sed -n 2p a.txt)" two
same "patch from a pipe" "$(cat "$T/multi.diff" | patch_wasm -p1 -s; echo "status $?"; sed -n 2p a.txt)" $'status 0\n2'
same "no temporary file" "$(ls -A . src/lib docs "$T/tmp" | grep -v -e : -e '^$')" $'a.txt\ndocs\nsrc\nold.txt\nutil.c'

# There is no terminal: patch must not wait for an answer.
check "previously applied" 1 $'patching file a.txt\nReversed (or previously applied) patch detected!  Assume -R? [n] \nApply anyway? [n] \nSkipping patch.\n1 out of 1 hunk ignored -- saving rejects to file a.txt.rej' a.txt <"$T/context.diff"

reset
cp "$T/context.diff" context.diff
check "output to standard output" 0 $'one\n2\nthree\nfour\nfive\nsix\nseven\neight\nnine\nten' -o - a.txt context.diff
same "messages on standard error" "$(cat "$T/err")" "patching file - (read from a.txt)"
check "context diff with a backup" 0 "patching file a.txt" -b -i context.diff
same "backup file" "$(sed -n 2p a.txt.orig; sed -n 2p a.txt)" $'two\n2'

reset
check "git diff" 0 $'patching file list/b.txt (renamed from a.txt)\npatching file docs/old.txt\npatching file tools/new.sh' -p1 <"$T/git.diff"
same "no message about the file mode" "$(cat "$T/err")" ""
same "renamed, deleted and new files" "$(ls -AR | tr '\n' ' '; sed -n 9p list/b.txt; cat tools/new.sh)" $'.: list src tools  ./list: b.txt  ./src: lib  ./src/lib: util.c  ./tools: new.sh 9\necho new'

reset
check "offset and fuzz" 0 $'patching file a.txt\nHunk #1 succeeded at 3 with fuzz 2 (offset -2 lines).' -p1 <"$T/inexact.diff"
reset
check "failed hunk" 1 $'patching file a.txt\nHunk #1 FAILED at 1.\n1 out of 2 hunks FAILED -- saving rejects to file a.txt.rej' -p1 <"$T/fail.diff"
same "reject file" "$(sed -n 3,7p a.txt.rej)" $'@@ -1,3 +1,3 @@\n one\n-TWO\n+2\n three'
same "other hunk applied" "$(sed -n 9p a.txt)" 9

# A file of 2000 lines with 50 changes.
reset
seq 2000 >big.txt
{
  printf -- '--- big.txt\n+++ big.txt\n'
  for ((i = 20; i <= 2000; i += 40)); do
    printf '@@ -%d,3 +%d,3 @@\n %d\n-%d\n+changed\n %d\n' $((i - 1)) $((i - 1)) $((i - 1)) "$i" $((i + 1))
  done
} >"$T/big.diff"
check "50 hunks" 0 "patching file big.txt" <"$T/big.diff"
same "50 changed lines" "$(grep -c changed big.txt)" 50

# Errors: the message starts with the program name.
reset
check "missing patch file" 2 "" -p1 -i missing.diff
same "missing patch file message" "$(cat "$T/err")" "patch: **** Can't open patch file missing.diff : No such file or directory"
check "ed script" 2 "" a.txt <"$T/ed.diff"
same "ed script message" "$(cat "$T/err")" "patch: **** ed scripts are not supported in this sandbox; use a unified diff (diff -u)"
same "no temporary file after an error" "$(ls -A . "$T/tmp" | grep -v -e : -e '^$')" $'a.txt\ndocs\nsrc'
version="$(patch_wasm --version)"
same "release number" "${version%%$'\n'*}" "GNU patch 2.8.1"

if [[ $failures -ne 0 ]]; then
  echo "$failures check(s) failed"
  exit 1
fi
echo "All checks passed"
