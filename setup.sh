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

update_submodules() {
  # Force HTTP/1.1: some GitLab instances drop long HTTP/2 fetches with
  # "RPC failed; curl 56 ... unexpected disconnect while reading sideband".
  git -c http.version=HTTP/1.1 \
      -c http.lowSpeedLimit=1000 \
      -c http.lowSpeedTime=60 \
      submodule update --init --recursive --force --jobs 1
}

retry_submodules() {
  local attempt
  for attempt in 1 2 3; do
    if update_submodules; then
      return 0
    fi
    if ((attempt < 3)); then
      echo "Submodule update failed (attempt $attempt/3), retrying..." >&2
      sleep $((attempt * 2))
    fi
  done
  return 1
}

if ! retry_submodules; then
  echo "Submodule update failed; retrying mesa from GitHub mirror..." >&2
  git config submodule.mesa.url https://github.com/Mesa3D/mesa.git
  if ! retry_submodules; then
    echo "Submodule update failed after retries." >&2
    exit 1
  fi
fi
