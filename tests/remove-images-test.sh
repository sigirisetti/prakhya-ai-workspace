#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf -- "$WORK_DIR"' EXIT
export IMAGES_FIXTURE="$WORK_DIR/images"
export REMOVE_LOG="$WORK_DIR/removed"
mkdir -p "$WORK_DIR/bin"

cat > "$WORK_DIR/bin/docker" <<'EOF'
#!/usr/bin/env bash
if [[ "$1 $2" == 'image ls' ]]; then
  if [[ "${FAIL_LIST:-false}" == true ]]; then exit 1; fi
  cat "$IMAGES_FIXTURE"
elif [[ "$1 $2" == 'image rm' ]]; then
  printf '%s\n' "$3" >> "$REMOVE_LOG"
  if [[ "$3" == "${FAIL_IMAGE:-}" ]]; then exit 1; fi
else
  printf 'Unexpected Docker command: %s\n' "$*" >&2
  exit 1
fi
EOF
chmod +x "$WORK_DIR/bin/docker"
export PATH="$WORK_DIR/bin:$PATH"

cat > "$IMAGES_FIXTURE" <<'EOF'
prakhya-ai-api 1.0.0
prakhya-ai-api 1.0-SNAPSHOT
document-parser 1.0-SNAPSHOT
ingestion-orchestrator 1.0-SNAPSHOT
knowledge-graph-api 1.0-SNAPSHOT
vector-db-api 1.0-SNAPSHOT
sow-app 1.0-SNAPSHOT
us-central1-docker.pkg.dev/prakhya-ai/prakhya-ai/knowledge-graph-api 1.0-SNAPSHOT
us-central1-docker.pkg.dev/prakhya-ai/prakhya-ai/prakhya-ai-agent 1.0.0
public.ecr.aws/prakhya-ai/prakhya-ai-api v1
prakhya-ai.azurecr.io/prakhya-ai-ui v1
ghcr.io/sigirisetti/prakhya-ai-sow v1
prakhya-ai-api <none>
<none> <none>
docker.dragonflydb.io/dragonflydb/dragonfly latest
rabbitmq 3-management
other.example/prakhya-ai-api v1
us-central1-docker.pkg.dev/other/prakhya-ai/prakhya-ai-api v1
prakhya-ai-tools/unrelated v1
EOF
cat > "$WORK_DIR/expected" <<'EOF'
prakhya-ai-api:1.0.0
prakhya-ai-api:1.0-SNAPSHOT
document-parser:1.0-SNAPSHOT
ingestion-orchestrator:1.0-SNAPSHOT
knowledge-graph-api:1.0-SNAPSHOT
vector-db-api:1.0-SNAPSHOT
sow-app:1.0-SNAPSHOT
us-central1-docker.pkg.dev/prakhya-ai/prakhya-ai/knowledge-graph-api:1.0-SNAPSHOT
us-central1-docker.pkg.dev/prakhya-ai/prakhya-ai/prakhya-ai-agent:1.0.0
public.ecr.aws/prakhya-ai/prakhya-ai-api:v1
prakhya-ai.azurecr.io/prakhya-ai-ui:v1
ghcr.io/sigirisetti/prakhya-ai-sow:v1
EOF

: > "$REMOVE_LOG"
"$SCRIPT_DIR/../remove-images.sh" --dry-run > "$WORK_DIR/preview"
diff -u "$WORK_DIR/expected" "$WORK_DIR/preview"
[[ ! -s "$REMOVE_LOG" ]]

"$SCRIPT_DIR/../remove-images.sh" > /dev/null
diff -u "$WORK_DIR/expected" "$REMOVE_LOG"

: > "$REMOVE_LOG"
if FAIL_IMAGE=prakhya-ai-api:1.0.0 "$SCRIPT_DIR/../remove-images.sh" > /dev/null 2>&1; then
  printf 'Expected an image removal failure\n' >&2
  exit 1
fi
diff -u "$WORK_DIR/expected" "$REMOVE_LOG"

: > "$REMOVE_LOG"
if FAIL_LIST=true "$SCRIPT_DIR/../remove-images.sh" > /dev/null 2>&1; then
  printf 'Expected a Docker listing failure\n' >&2
  exit 1
fi
[[ ! -s "$REMOVE_LOG" ]]
if "$SCRIPT_DIR/../remove-images.sh" invalid > /dev/null 2>&1; then
  printf 'Expected invalid arguments to fail\n' >&2
  exit 1
fi
printf 'rabbitmq 3-management\n' > "$IMAGES_FIXTURE"
"$SCRIPT_DIR/../remove-images.sh" > "$WORK_DIR/empty"
grep -Fx 'No matching Prakhya images found.' "$WORK_DIR/empty" > /dev/null
[[ ! -s "$REMOVE_LOG" ]]

printf 'remove-images tests passed\n'
