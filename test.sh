#!/bin/bash
# Runs the installed app against a throwaway folder: trash, undo, folders, links, odd names, protected folders.
set -euo pipefail
T="$(cd "$(mktemp -d)" && pwd -P)"; mkdir -p "$T/files/folder" "$T/outside" "$T/state"; F="$T/files"
touch "$F/.swipe-clean-fixture"; echo hi > "$F/plain.txt"; echo hi > "$F/it's \"odd\" ünï 日本.txt"
mkdir -p "$F/secrets" "$F/folder/.deep/repo/.git"; echo k > "$F/secrets/.env"; touch "$F/secrets/.DS_Store"
echo a > "$F/folder/a.txt"; echo b > "$F/folder/b.txt"; echo keep > "$T/outside/precious.txt"; ln -s "$T/outside" "$F/link-to-outside"
open -n -W "${1:-$HOME/Applications/Swipe Clean.app}" --args --selftest "$F" --state "$T/state" --out "$T/result.txt"
cat "$T/result.txt"; echo; ! grep -q FAIL "$T/result.txt"
