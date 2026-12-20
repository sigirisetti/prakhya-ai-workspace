#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ORG="${GITHUB_ORG:-sigirisetti}"
REPOS_ROOT="${REPOS_ROOT:-$SCRIPT_DIR}"
mapfile -t REPOSITORIES < <(awk '/^repositories:/ { section=1; next } section && /^  - / { print $2 }' "$SCRIPT_DIR/repos.yaml")

for repository in "${REPOSITORIES[@]}"; do
  if [[ -d "$REPOS_ROOT/$repository/.git" ]]; then
    printf 'Already cloned: %s\n' "$repository"
    continue
  fi
  git clone "git@github.com:$ORG/$repository.git" "$REPOS_ROOT/$repository"
done