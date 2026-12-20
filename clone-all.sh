#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ORG="${GITHUB_ORG:-sigirisetti}"
mapfile -t REPOSITORIES < <(awk '/^repositories:/ { section=1; next } section && /^  - / { print $2 }' "$SCRIPT_DIR/repos.yaml")

for repository in "${REPOSITORIES[@]}"; do
  if [[ -d "$SCRIPT_DIR/$repository/.git" ]]; then
    printf 'Already cloned: %s\n' "$repository"
    continue
  fi
  git clone "git@github.com:$ORG/$repository.git" "$SCRIPT_DIR/$repository"
done