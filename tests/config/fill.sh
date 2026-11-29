#!/usr/bin/env bash
# Copies every file in <src-dir> to <out-dir> with <PLACEHOLDER>s replaced from <values.env>.
# Usage: bash tests/config/fill.sh <values.env> <src-dir> <out-dir>
set -euo pipefail

values="$1"; src="$2"; out="$3"
mkdir -p "$out"

args=()
while IFS='=' read -r key value; do
  [[ -z "$key" || "$key" == \#* ]] && continue
  args+=(-e "s|<${key}>|${value}|g")
done < "$values"

for f in "$src"/*; do
  [ -f "$f" ] || continue
  sed "${args[@]}" "$f" > "$out/$(basename "$f")"
done
