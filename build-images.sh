#!/usr/bin/env bash
set -euo pipefail

usage() {
  printf 'Usage: %s [local|gcp]\n' "${0##*/}"
}

if [[ $# -gt 1 ]]; then
  usage >&2
  exit 2
fi

PROFILE="${1:-local}"
case "$PROFILE" in
  local) IMAGE_PREFIX="" ;;
  gcp) IMAGE_PREFIX="us-central1-docker.pkg.dev/prakhya-ai/prakhya-ai/" ;;
  -h|--help) usage; exit 0 ;;
  *) usage >&2; exit 2 ;;
esac

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
if [[ -z "${REPOS_ROOT:-}" ]]; then
  if [[ -d "$SCRIPT_DIR/prakhya-ai-platform" ]]; then
    REPOS_ROOT="$SCRIPT_DIR"
  else
    REPOS_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
  fi
fi
PLATFORM_VERSION="${PLATFORM_VERSION:-1.0.0-SNAPSHOT}"
IMAGE_TAG="${IMAGE_TAG:-1.0.0}"

SERVICES=(
  prakhya-ai-api
  prakhya-ai-gateway
  prakhya-ai-chat-service
  prakhya-ai-ingestion-orchestrator
  prakhya-ai-document-parser
  prakhya-ai-vector-db-api
  prakhya-ai-knowledge-graph-api
  prakhya-ai-sow
)

for command in mvn docker; do
  if ! command -v "$command" >/dev/null 2>&1; then
    printf 'Required command not found: %s\n' "$command" >&2
    exit 1
  fi
done

for repository in prakhya-ai-platform "${SERVICES[@]}" prakhya-ai-tika-custom; do
  if [[ ! -f "$REPOS_ROOT/$repository/pom.xml" ]]; then
    printf 'Missing Maven project: %s\n' "$REPOS_ROOT/$repository/pom.xml" >&2
    exit 1
  fi
done

for repository in prakhya-ai-tika-custom prakhya-ai-retrieval-generation prakhya-ai-ui; do
  if [[ ! -f "$REPOS_ROOT/$repository/Dockerfile" ]]; then
    printf 'Missing Dockerfile: %s\n' "$REPOS_ROOT/$repository/Dockerfile" >&2
    exit 1
  fi
done

printf '=== Installing platform (%s) ===\n' "$PROFILE"
mvn -B -f "$REPOS_ROOT/prakhya-ai-platform/pom.xml" "-P$PROFILE" \
  -Drevision="$PLATFORM_VERSION" -DskipTests clean install

for service in "${SERVICES[@]}"; do
  image="${IMAGE_PREFIX}${service}:${IMAGE_TAG}"
  printf '\n=== Building %s ===\n' "$image"
  mvn -B -f "$REPOS_ROOT/$service/pom.xml" "-P$PROFILE" -DskipTests \
    -Dspring-boot.build-image.skip=false "-Dspring-boot.build-image.imageName=$image" \
    clean install spring-boot:build-image
done

printf '\n=== Building %s ===\n' "${IMAGE_PREFIX}prakhya-ai-tika-custom:${IMAGE_TAG}"
mvn -B -f "$REPOS_ROOT/prakhya-ai-tika-custom/pom.xml" "-P$PROFILE" -DskipTests clean install
docker build -t "${IMAGE_PREFIX}prakhya-ai-tika-custom:${IMAGE_TAG}" "$REPOS_ROOT/prakhya-ai-tika-custom"

printf '\n=== Building %s ===\n' "${IMAGE_PREFIX}prakhya-ai-agent:${IMAGE_TAG}"
docker build -t "${IMAGE_PREFIX}prakhya-ai-agent:${IMAGE_TAG}" "$REPOS_ROOT/prakhya-ai-retrieval-generation"

printf '\n=== Building %s ===\n' "${IMAGE_PREFIX}prakhya-ai-ui:${IMAGE_TAG}"
docker build -t "${IMAGE_PREFIX}prakhya-ai-ui:${IMAGE_TAG}" "$REPOS_ROOT/prakhya-ai-ui"
