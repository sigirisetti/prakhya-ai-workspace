#!/usr/bin/env bash
set -euo pipefail

usage() {
  printf 'Usage: %s [--dry-run]\n' "${0##*/}"
}

if [[ $# -gt 1 ]]; then
  usage >&2
  exit 2
fi

case "${1:-}" in
  "") dry_run=false ;;
  --dry-run) dry_run=true ;;
  -h|--help) usage; exit 0 ;;
  *) usage >&2; exit 2 ;;
esac

if ! command -v docker >/dev/null 2>&1; then
  printf 'Required command not found: docker\n' >&2
  exit 1
fi

is_service_image() {
  case "$1" in
    prakhya-ai-*|document-parser|ingestion-orchestrator|knowledge-graph-api|vector-db-api|sow-app|agent)
      [[ "$1" != */* ]]
      ;;
    *) return 1 ;;
  esac
}

if ! images="$(docker image ls --format '{{.Repository}} {{.Tag}}')"; then
  printf 'Failed to list Docker images.\n' >&2
  exit 1
fi

found=false
failed=false
while read -r repository tag; do
  [[ -n "$repository" && -n "$tag" && "$tag" != '<none>' ]] || continue
  name="$repository"
  case "$repository" in
    us-central1-docker.pkg.dev/prakhya-ai/prakhya-ai/*)
      name="${repository#us-central1-docker.pkg.dev/prakhya-ai/prakhya-ai/}" ;;
    public.ecr.aws/prakhya-ai/*)
      name="${repository#public.ecr.aws/prakhya-ai/}" ;;
    prakhya-ai.azurecr.io/*)
      name="${repository#prakhya-ai.azurecr.io/}" ;;
    ghcr.io/sigirisetti/*)
      name="${repository#ghcr.io/sigirisetti/}" ;;
  esac
  if ! is_service_image "$name"; then
    continue
  fi

  image="${repository}:${tag}"
  found=true
  if "$dry_run"; then
    printf '%s\n' "$image"
  else
    printf 'Removing %s\n' "$image"
    if ! docker image rm "$image"; then
      failed=true
    fi
  fi
done <<< "$images"

if ! "$found"; then
  printf 'No matching Prakhya images found.\n'
fi
if "$failed"; then
  printf 'Some images could not be removed; check for containers using them.\n' >&2
  exit 1
fi
