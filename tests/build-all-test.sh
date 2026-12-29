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
EOF
chmod +x "$WORK_DIR/bin/mvn"
export PATH="$WORK_DIR/bin:$PATH"

for repository in prakhya-ai-platform prakhya-ai-api prakhya-ai-gateway \
  prakhya-ai-chat-service prakhya-ai-ingestion-orchestrator prakhya-ai-document-parser \
  prakhya-ai-vector-db-api prakhya-ai-knowledge-graph-api \
  prakhya-ai-tika-custom prakhya-ai-sow; do
  mkdir -p "$REPOS_ROOT/$repository"
  touch "$REPOS_ROOT/$repository/pom.xml"
done

assert_log() {
  if ! grep -F -- "$1" "$BUILD_LOG" >/dev/null; then
    printf 'Missing log entry: %s\n' "$1" >&2
    exit 1
  fi
}

: > "$BUILD_LOG"
"$SCRIPT_DIR/../build-all.sh" >/dev/null
[[ "$(wc -l < "$BUILD_LOG")" -eq 10 ]]
assert_log "prakhya-ai-platform/pom.xml] [-Plocal] [-Drevision=1.0.0-SNAPSHOT] [-DskipTests] [clean] [install]"
assert_log "prakhya-ai-sow/pom.xml] [-Plocal] [-DskipTests] [clean] [verify]"

: > "$BUILD_LOG"
"$SCRIPT_DIR/../build-all.sh" --run-tests >/dev/null
[[ "$(wc -l < "$BUILD_LOG")" -eq 10 ]]
assert_log "prakhya-ai-platform/pom.xml] [-Plocal] [-Drevision=1.0.0-SNAPSHOT] [clean] [install]"
assert_log "prakhya-ai-sow/pom.xml] [-Plocal] [clean] [verify]"
if grep -F -- '-DskipTests' "$BUILD_LOG" >/dev/null; then
  printf 'Run-tests mode unexpectedly skipped tests\n' >&2
  exit 1
fi

: > "$BUILD_LOG"
if "$SCRIPT_DIR/../build-all.sh" --invalid >/dev/null 2>&1; then
  printf 'Expected an invalid option to fail\n' >&2
  exit 1
fi
[[ ! -s "$BUILD_LOG" ]]

printf 'build-all tests passed\n'
