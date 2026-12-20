#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PLATFORM_VERSION="${PLATFORM_VERSION:-1.0.0-SNAPSHOT}"
SERVICES=(
  prakhya-ai-api
  prakhya-ai-gateway
  prakhya-ai-chat-service
  prakhya-ai-ingestion-orchestrator
  prakhya-ai-document-parser
  prakhya-ai-vector-db-api
  prakhya-ai-graph-db-api
  prakhya-ai-knowledge-graph-api
  prakhya-ai-tika-custom
  prakhya-ai-sow
)

mvn -B -f "$SCRIPT_DIR/prakhya-ai-platform/pom.xml" -Plocal -Drevision="$PLATFORM_VERSION" -DskipTests install
for service in "${SERVICES[@]}"; do
  printf '\n=== Building %s ===\n' "$service"
  mvn -B -f "$SCRIPT_DIR/$service/pom.xml" -Plocal -DskipTests verify
done