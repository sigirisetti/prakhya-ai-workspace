#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf -- "$WORK_DIR"' EXIT
export REPOS_ROOT="$WORK_DIR/repositories with spaces"
export BUILD_LOG="$WORK_DIR/build.log"
mkdir -p "$WORK_DIR/bin" "$REPOS_ROOT"

cat > "$WORK_DIR/bin/mvn" <<'EOF'
#!/usr/bin/env bash
printf '%s' "${0##*/}" >> "$BUILD_LOG"
printf ' [%s]' "$@" >> "$BUILD_LOG"
printf '\n' >> "$BUILD_LOG"
if [[ -n "${FAIL_ON:-}" && "$*" == *"$FAIL_ON"* ]]; then exit 1; fi
EOF
cp "$WORK_DIR/bin/mvn" "$WORK_DIR/bin/docker"
chmod +x "$WORK_DIR/bin/mvn" "$WORK_DIR/bin/docker"
export PATH="$WORK_DIR/bin:$PATH"

for repository in prakhya-ai-platform prakhya-ai-api prakhya-ai-gateway \
  prakhya-ai-chat-service prakhya-ai-ingestion-orchestrator prakhya-ai-document-parser \
  prakhya-ai-vector-db-api prakhya-ai-knowledge-graph-api \
  prakhya-ai-tika-custom prakhya-ai-sow; do
  mkdir -p "$REPOS_ROOT/$repository"
  touch "$REPOS_ROOT/$repository/pom.xml"
done
for repository in prakhya-ai-tika-custom prakhya-ai-retrieval-generation prakhya-ai-ui; do
  mkdir -p "$REPOS_ROOT/$repository"
  touch "$REPOS_ROOT/$repository/Dockerfile"
done

assert_log() {
  if ! grep -F -- "$1" "$BUILD_LOG" >/dev/null; then
    printf 'Missing log entry: %s\n' "$1" >&2
    exit 1
  fi
}

: > "$BUILD_LOG"
IMAGE_TAG=2.3.4 PLATFORM_VERSION=1.2.3 "$SCRIPT_DIR/../build-images.sh" gcp >/dev/null
[[ "$(wc -l < "$BUILD_LOG")" -eq 13 ]]
assert_log "prakhya-ai-platform/pom.xml] [-Pgcp] [-Drevision=1.2.3] [-DskipTests] [clean] [install]"
if grep -F 'prakhya-ai-graph-db-api' "$BUILD_LOG" >/dev/null; then
  printf 'Graph library must not be built as a service image\n' >&2
  exit 1
fi
assert_log "prakhya-ai-sow/pom.xml] [-Pgcp] [-DskipTests] [-Dspring-boot.build-image.skip=false] [-Dspring-boot.build-image.imageName=us-central1-docker.pkg.dev/prakhya-ai/prakhya-ai/prakhya-ai-sow:2.3.4] [clean] [install] [spring-boot:build-image]"
assert_log "docker [build] [-t] [us-central1-docker.pkg.dev/prakhya-ai/prakhya-ai/prakhya-ai-tika-custom:2.3.4]"
assert_log "docker [build] [-t] [us-central1-docker.pkg.dev/prakhya-ai/prakhya-ai/prakhya-ai-agent:2.3.4]"
assert_log "docker [build] [-t] [us-central1-docker.pkg.dev/prakhya-ai/prakhya-ai/prakhya-ai-ui:2.3.4]"

: > "$BUILD_LOG"
"$SCRIPT_DIR/../build-images.sh" >/dev/null
assert_log "[-Plocal] [-DskipTests] [-Dspring-boot.build-image.skip=false] [-Dspring-boot.build-image.imageName=prakhya-ai-api:1.0.0]"

: > "$BUILD_LOG"
if FAIL_ON=prakhya-ai-gateway/pom.xml "$SCRIPT_DIR/../build-images.sh" local >/dev/null 2>&1; then
  printf 'Expected Maven failure to stop the build\n' >&2
  exit 1
fi
[[ "$(wc -l < "$BUILD_LOG")" -eq 3 ]]

: > "$BUILD_LOG"
if "$SCRIPT_DIR/../build-images.sh" invalid >/dev/null 2>&1; then
  printf 'Expected an invalid profile to fail\n' >&2
  exit 1
fi
[[ ! -s "$BUILD_LOG" ]]

rm "$REPOS_ROOT/prakhya-ai-ui/Dockerfile"
if "$SCRIPT_DIR/../build-images.sh" local >/dev/null 2>&1; then
  printf 'Expected a missing Dockerfile to fail\n' >&2
  exit 1
fi
[[ ! -s "$BUILD_LOG" ]]
printf 'build-images tests passed\n'
