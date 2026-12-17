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
  mapfile -t files < <(find configs -maxdepth 1 -type f -print | sort)
  ((${#files[@]})) || { echo "no configs found in configs/" >&2; exit 1; }
fi

: >config
for f in "${files[@]}"; do
  printf '# --- %s ---\n' "$f" >>config
  cat "$f" >>config
  printf '\n' >>config
done

git add -A
if git diff --cached --quiet; then
  echo "nothing to commit"
else
  msg="Update config"
  (($#)) && msg="Update config: $*"
  git commit -m "$msg"
fi
git push -u origin HEAD
