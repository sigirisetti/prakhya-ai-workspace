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
if [[ "${0##*/}" == mvn && "$*" == *package* ]]; then
  # Fake the jar whose name carries ${project.version}.
  args="$*"
  pom="${args#*-f }"
  directory="${pom%%/pom.xml*}"
  version=1.0.0-SNAPSHOT
  [[ "$args" != *-Drevision=* ]] || { version="${args#*-Drevision=}"; version="${version%% *}"; }
  rm -rf "$directory/target"
  mkdir -p "$directory/target"
  touch "$directory/target/${directory##*/}-$version.jar"
fi
if [[ "${0##*/} $1 $2" == "kubectl get deployments" ]]; then
  printf 'api api=ghcr.io/sigirisetti/prakhya-ai-api:1.0.0-SNAPSHOT\nui ui=ghcr.io/sigirisetti/prakhya-ai-ui:2.0.1 auth-proxy=proxy:1\nother other=ghcr.io/sigirisetti/other:1\n'
fi
EOF
cp "$WORK_DIR/bin/mvn" "$WORK_DIR/bin/docker"
cp "$WORK_DIR/bin/mvn" "$WORK_DIR/bin/minikube"
cp "$WORK_DIR/bin/mvn" "$WORK_DIR/bin/kubectl"
cp "$WORK_DIR/bin/mvn" "$WORK_DIR/bin/helm"
chmod +x "$WORK_DIR/bin/"*
export PATH="$WORK_DIR/bin:$PATH"

mkdir -p "$REPOS_ROOT/prakhya-ai-infra/scripts/helm"
printf 'printf "install %%s\\n" "$*" >> "$BUILD_LOG"\n' > "$REPOS_ROOT/prakhya-ai-infra/scripts/helm/install_services.sh"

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
assert_log "docker [build] [-t] [ghcr.io/sigirisetti/prakhya-ai-api:1.0.0-SNAPSHOT]"
assert_log "docker [build] [-t] [ghcr.io/sigirisetti/prakhya-ai-ui:2.0.1]"

build --services api --tag 1.4.0
assert_log "prakhya-ai-api/pom.xml] [-Drevision=1.4.0]"
assert_log "docker [build] [-t] [ghcr.io/sigirisetti/prakhya-ai-api:1.4.0]"

build --services api --tag dev
if grep -F -- "-Drevision=dev" "$BUILD_LOG" >/dev/null; then
  printf 'Non-version tags must not set the Maven revision\n' >&2
  exit 1
fi

build --services api,prakhya-ai-ui --push
assert_lines 6
assert_log "docker [push] [ghcr.io/sigirisetti/prakhya-ai-api:1.0.0-SNAPSHOT]"
assert_log "docker [push] [ghcr.io/sigirisetti/prakhya-ai-ui:2.0.1]"

build --services ui,agent --load-minikube --tag dev
assert_lines 8
assert_log "docker [save] [ghcr.io/sigirisetti/prakhya-ai-agent:dev]"
assert_log "docker [load]"

if FAIL_ON=docker-env build --services ui --load-minikube; then
  printf 'Expected an unreachable minikube to fail the build\n' >&2
  exit 1
fi

assert_no_log() {
  if grep -F -- "$1" "$BUILD_LOG" >/dev/null; then
    printf 'Unexpected log entry: %s\n' "$1" >&2
    exit 1
  fi
}

build --deploy
assert_log "install local --cloud gcp"
assert_log "kubectl [rollout] [restart] [deployment/api]"
assert_no_log "[deployment/other]"

build --deploy --cloud aws
assert_log "install local --cloud aws"

build --deploy --cloud azure
assert_log "install local --cloud azure"
assert_log "kubectl [rollout] [restart] [deployment/api]"
assert_no_log "[deployment/other]"

build --services ui --deploy
assert_log "kubectl [rollout] [restart] [deployment/ui]"
assert_no_log "install local"
assert_no_log "[deployment/api]"

build --services ui --deploy --tag dev
assert_log "kubectl [set] [image] [deployment/ui] [ui=ghcr.io/sigirisetti/prakhya-ai-ui:dev]"

if build --services agent --deploy; then
  printf 'Expected a service without a deployment to fail\n' >&2
  exit 1
fi

build --services api --offline --registry registry.example/team
assert_log "mvn [-B] [-o] [-f]"
assert_log "docker [build] [-t] [registry.example/team/prakhya-ai-api:1.0.0-SNAPSHOT]"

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
assert_rejected --push --deploy
assert_rejected --cloud azure
assert_rejected --deploy --services api --cloud azure
assert_rejected --deploy --registry registry.example/team
rm "$REPOS_ROOT/prakhya-ai-ui/Dockerfile"
assert_rejected
printf 'build-images tests passed\n'
