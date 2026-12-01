#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOL="$ROOT/package/contents/code/cachectl.sh"
fail() { echo "FAIL: $*" >&2; exit 1; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

screen_a="screena"
screen_b="screenb"
mkdir -p "$tmp/files"
printf 'photo' > "$tmp/files/one.jpg"
printf 'photo-two' > "$tmp/files/two.jpg"
printf 'photo-three' > "$tmp/files/three.jpg"

"$TOOL" touch "$tmp" "$screen_a" 2 one
"$TOOL" touch "$tmp" "$screen_a" 2 two
"$TOOL" touch "$tmp" "$screen_a" 2 three

[[ -f "$tmp/files/three.jpg" ]] || fail "newest photo was deleted"
[[ -f "$tmp/files/two.jpg" ]] || fail "second photo was deleted"
[[ ! -f "$tmp/files/one.jpg" ]] || fail "oldest photo was kept after the limit"
read -r count bytes < <("$TOOL" stat "$tmp" "$screen_a")
[[ "$count" == "2" ]] || fail "expected 2 cached photos, got $count"

# The other screen still lists the oldest photo, so a later eviction must keep the file.
printf 'photo' > "$tmp/files/one.jpg"
"$TOOL" touch "$tmp" "$screen_b" 2 one
"$TOOL" touch "$tmp" "$screen_a" 1 three
[[ -f "$tmp/files/one.jpg" ]] || fail "deleted a photo still used by another screen"
"$TOOL" clear "$tmp" "$screen_b"
[[ ! -f "$tmp/files/one.jpg" ]] || fail "cleared screen left a photo no screen lists"
[[ -f "$tmp/files/three.jpg" ]] || fail "clear removed the other screen's photo"

listed="$("$TOOL" list "$tmp" "$screen_a")"
[[ "$listed" == "three" ]] || fail "list should contain only the remaining photo, got $listed"
rm -f "$tmp/files/three.jpg"
listed="$("$TOOL" list "$tmp" "$screen_a")"
[[ -z "$listed" ]] || fail "list included a missing file: $listed"

echo "cachectl ok"
