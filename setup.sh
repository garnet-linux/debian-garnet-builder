#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

if (($#)); then
  files=()
  for name in "$@"; do
    f="configs/$name"
    [[ -f "$f" ]] || f="configs/$name.config"
    [[ -f "$f" ]] || { echo "config not found: $name" >&2; exit 1; }
    files+=("$f")
  done
else
  mapfile -t files < <(find configs -maxdepth 1 -type f ! -name default -print | sort)
  if [[ -f configs/default ]]; then
    files+=("configs/default")
  fi
  ((${#files[@]})) || { echo "no configs found in configs/" >&2; exit 1; }
fi

mkdir -p build
: >build/config
for f in "${files[@]}"; do
  printf '# --- %s ---\n' "$f" >>build/config
  cat "$f" >>build/config
  printf '\n' >>build/config
done

git submodule update --init --recursive
