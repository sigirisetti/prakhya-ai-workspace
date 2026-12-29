#!/usr/bin/env bash
set -euo pipefail

usage() {
  printf 'Usage: %s [--skip-tests|--run-tests]\n' "${0##*/}"
}

TEST_MODE="skip"
for arg in "$@"; do
  case "$arg" in
    --skip-tests) TEST_MODE="skip" ;;
    --run-tests) TEST_MODE="run" ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# Repositories are expected either inside this workspace directory (after clone-all.sh)
# or as siblings of it (e.g. a prakhya.ai umbrella checkout). Override with REPOS_ROOT.
if [[ -z "${REPOS_ROOT:-}" ]]; then
  if [[ -d "$SCRIPT_DIR/prakhya-ai-platform" ]]; then
    REPOS_ROOT="$SCRIPT_DIR"
  else
    REPOS_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
  fi
fi
PLATFORM_VERSION="${PLATFORM_VERSION:-1.0.0-SNAPSHOT}"
SERVICES=(
  prakhya-ai-api
  prakhya-ai-gateway
  prakhya-ai-chat-service
  prakhya-ai-ingestion-orchestrator
  prakhya-ai-document-parser
  prakhya-ai-vector-db-api
  prakhya-ai-knowledge-graph-api
  prakhya-ai-tika-custom
  prakhya-ai-sow
)

printf '=== Repositories root: %s ===\n' "$REPOS_ROOT"
if [[ "$TEST_MODE" == "skip" ]]; then
  TEST_ARGS=(-DskipTests)
else
  TEST_ARGS=()
fi

# 'clean' keeps resources that were deleted from the sources (such as retired application-*.yaml
# profile files) out of the jars.
mvn -B -f "$REPOS_ROOT/prakhya-ai-platform/pom.xml" -Plocal -Drevision="$PLATFORM_VERSION" "${TEST_ARGS[@]}" clean install
for service in "${SERVICES[@]}"; do
  printf '\n=== Building %s ===\n' "$service"
  mvn -B -f "$REPOS_ROOT/$service/pom.xml" -Plocal "${TEST_ARGS[@]}" clean verify
done