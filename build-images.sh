#!/usr/bin/env bash
# Builds one cloud-neutral image per service; the target cloud is chosen at deploy time.
set -euo pipefail

usage() {
  cat <<EOF
Usage: ${0##*/} [options]

  --services a,b     Only build these images ('prakhya-ai-' prefix optional; see services.conf).
  --tag TAG          Tag for every image (default: the version pinned in the infra umbrella chart).
  --registry REG     Image name prefix, for example ghcr.io/sigirisetti (default: none).
  --push             Push images (registry default: ghcr.io/sigirisetti).
  --load-minikube    Load images into the local minikube cluster.
  --platforms LIST   For example linux/amd64,linux/arm64 (needs --push and docker buildx).
  --offline          Run Maven offline. Dependencies and base images must already be cached.
EOF
}

fail() {
  printf '%s\n' "$1" >&2
  exit "${2:-1}"
}

SELECTED=""
TAG="${IMAGE_TAG:-}"
REGISTRY=""
PUSH=false
LOAD_MINIKUBE=false
PLATFORMS=""
MVN_ARGS=(-B)
while [[ $# -gt 0 ]]; do
  case "$1" in
    --services|--tag|--registry|--platforms)
      [[ -n "${2:-}" && "$2" != --* ]] || fail "$1 requires a value" 2
      case "$1" in
        --services) SELECTED="$2" ;;
        --tag) TAG="$2" ;;
        --registry) REGISTRY="${2%/}" ;;
        --platforms) PLATFORMS="$2" ;;
      esac
      shift 2 ;;
    --push) PUSH=true; shift ;;
    --load-minikube) LOAD_MINIKUBE=true; shift ;;
    --offline) MVN_ARGS+=(-o); shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done
[[ "$PUSH" == false || "$LOAD_MINIKUBE" == false ]] || fail "Use either --push or --load-minikube" 2
[[ -z "$PLATFORMS" || "$PUSH" == true ]] || fail "--platforms requires --push" 2
[[ "$PUSH" == false ]] || REGISTRY="${REGISTRY:-ghcr.io/sigirisetti}"

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
if [[ -z "${REPOS_ROOT:-}" ]]; then
  if [[ -d "$SCRIPT_DIR/prakhya-ai-platform" ]]; then
    REPOS_ROOT="$SCRIPT_DIR"
  else
    REPOS_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
  fi
fi
PLATFORM_VERSION="${PLATFORM_VERSION:-1.0.0-SNAPSHOT}"
UMBRELLA_CHART="$REPOS_ROOT/prakhya-ai-infra/charts/prakhya-ai-umbrella/Chart.yaml"

pinned_version() {
  local version=""
  if [[ -f "$UMBRELLA_CHART" ]]; then
    version="$(awk -v wanted="$1" '/^  - name:/ {name=$3} /^    version:/ && name == wanted {print $2}' "$UMBRELLA_CHART")"
  fi
  printf '%s' "${version:-1.0.0}"
}

NAMES=() REPOSITORIES=() TYPES=()
KNOWN=","
while read -r name repository type; do
  [[ -n "$name" && "$name" != \#* ]] || continue
  KNOWN+="$name,"
  if [[ -n "$SELECTED" ]]; then
    [[ ",$SELECTED," == *",$name,"* || ",$SELECTED," == *",${name#prakhya-ai-},"* ]] || continue
  fi
  NAMES+=("$name")
  REPOSITORIES+=("$repository")
  TYPES+=("$type")
done < "$SCRIPT_DIR/services.conf"

IFS=, read -r -a requested <<< "$SELECTED"
for name in "${requested[@]}"; do
  [[ "$KNOWN" == *",$name,"* || "$KNOWN" == *",prakhya-ai-$name,"* ]] || fail "Unknown service: $name" 2
done

needs_maven=false
for type in "${TYPES[@]}"; do
  [[ "$type" != maven ]] || needs_maven=true
done

commands=(docker)
[[ "$needs_maven" == false ]] || commands+=(mvn)
[[ "$LOAD_MINIKUBE" == false ]] || commands+=(minikube)
for command in "${commands[@]}"; do
  command -v "$command" >/dev/null 2>&1 || fail "Required command not found: $command"
done

if [[ "$needs_maven" == true && ! -f "$REPOS_ROOT/prakhya-ai-platform/pom.xml" ]]; then
  fail "Missing Maven project: $REPOS_ROOT/prakhya-ai-platform/pom.xml"
fi
for index in "${!NAMES[@]}"; do
  directory="$REPOS_ROOT/${REPOSITORIES[index]}"
  [[ -f "$directory/Dockerfile" ]] || fail "Missing Dockerfile: $directory/Dockerfile"
  [[ "${TYPES[index]}" != maven || -f "$directory/pom.xml" ]] || fail "Missing Maven project: $directory/pom.xml"
done

if [[ "$needs_maven" == true ]]; then
  printf '=== Installing platform ===\n'
  mvn "${MVN_ARGS[@]}" -f "$REPOS_ROOT/prakhya-ai-platform/pom.xml" \
    -Drevision="$PLATFORM_VERSION" -DskipTests clean install
fi

for index in "${!NAMES[@]}"; do
  name="${NAMES[index]}"
  directory="$REPOS_ROOT/${REPOSITORIES[index]}"
  image="${REGISTRY:+$REGISTRY/}$name:${TAG:-$(pinned_version "$name")}"
  printf '\n=== Building %s ===\n' "$image"
  if [[ "${TYPES[index]}" == maven ]]; then
    mvn "${MVN_ARGS[@]}" -f "$directory/pom.xml" -DskipTests clean package
  fi
  if [[ -n "$PLATFORMS" ]]; then
    docker buildx build --platform "$PLATFORMS" -t "$image" --push "$directory"
    continue
  fi
  docker build -t "$image" "$directory"
  [[ "$PUSH" == false ]] || docker push "$image"
  [[ "$LOAD_MINIKUBE" == false ]] || minikube image load "$image"
done
