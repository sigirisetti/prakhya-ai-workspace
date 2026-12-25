#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf -- "$WORK_DIR"' EXIT
export REPOS_ROOT="$WORK_DIR/repositories with spaces"
export BUILD_LOG="$WORK_DIR/build.log"
mkdir -p "$WORK_DIR/bin" "$REPOS_ROOT/prakhya-ai-platform"
touch "$REPOS_ROOT/prakhya-ai-platform/pom.xml"

cat > "$WORK_DIR/bin/mvn" <<'EOF'
#!/usr/bin/env bash
printf '%s' "${0##*/}" >> "$BUILD_LOG"
printf ' [%s]' "$@" >> "$BUILD_LOG"
printf '\n' >> "$BUILD_LOG"
if [[ -n "${FAIL_ON:-}" && "$*" == *"$FAIL_ON"* ]]; then exit 1; fi
EOF
cp "$WORK_DIR/bin/mvn" "$WORK_DIR/bin/docker"
cp "$WORK_DIR/bin/mvn" "$WORK_DIR/bin/minikube"
chmod +x "$WORK_DIR/bin/"*
export PATH="$WORK_DIR/bin:$PATH"

while read -r name repository type; do
  [[ -n "$name" && "$name" != \#* ]] || continue
  mkdir -p "$REPOS_ROOT/$repository"
  touch "$REPOS_ROOT/$repository/Dockerfile"
  [[ "$type" != maven ]] || touch "$REPOS_ROOT/$repository/pom.xml"
done < "$SCRIPT_DIR/../services.conf"

mkdir -p "$REPOS_ROOT/prakhya-ai-infra/charts/prakhya-ai-umbrella"
printf 'dependencies:\n  - name: prakhya-ai-api\n    version: 1.4.0\n  - name: prakhya-ai-ui\n    version: 2.0.1\n' \
  > "$REPOS_ROOT/prakhya-ai-infra/charts/prakhya-ai-umbrella/Chart.yaml"

build() {
  : > "$BUILD_LOG"
  "$SCRIPT_DIR/../build-images.sh" "$@" >/dev/null 2>&1
}
assert_log() {
  grep -F -- "$1" "$BUILD_LOG" >/dev/null || { printf 'Missing log entry: %s\n' "$1" >&2; exit 1; }
}
assert_lines() {
  [[ "$(wc -l < "$BUILD_LOG")" -eq "$1" ]] || { cat "$BUILD_LOG" >&2; exit 1; }
}
assert_rejected() {
  if build "$@"; then
    printf 'Expected failure: %s\n' "$*" >&2
    exit 1
  fi
  [[ ! -s "$BUILD_LOG" ]]
}

build
assert_lines 21
assert_log "docker [build] [-t] [prakhya-ai-api:1.4.0]"
assert_log "docker [build] [-t] [prakhya-ai-gateway:1.0.0]"

build --services api,prakhya-ai-ui --push
assert_lines 6
assert_log "docker [push] [ghcr.io/sigirisetti/prakhya-ai-api:1.4.0]"
assert_log "docker [push] [ghcr.io/sigirisetti/prakhya-ai-ui:2.0.1]"

build --services ui,agent --load-minikube --tag dev
assert_lines 4
assert_log "minikube [image] [load] [prakhya-ai-agent:dev]"

build --services api --offline --registry registry.example/team
assert_log "mvn [-B] [-o] [-f]"
assert_log "docker [build] [-t] [registry.example/team/prakhya-ai-api:1.4.0]"

build --services ui --push --platforms linux/amd64,linux/arm64
assert_lines 1
assert_log "docker [buildx] [build] [--platform] [linux/amd64,linux/arm64]"

if FAIL_ON=prakhya-ai-gateway/pom.xml build; then
  printf 'Expected Maven failure to stop the build\n' >&2
  exit 1
fi
assert_lines 4

assert_rejected gcp
assert_rejected --services nope
assert_rejected --platforms linux/arm64
assert_rejected --push --load-minikube
rm "$REPOS_ROOT/prakhya-ai-ui/Dockerfile"
assert_rejected
printf 'build-images tests passed\n'
