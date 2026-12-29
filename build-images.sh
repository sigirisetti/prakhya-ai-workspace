#!/usr/bin/env bash
# Builds one cloud-neutral image per service; the target cloud is chosen at deploy time.
set -euo pipefail

usage() {
  cat <<EOF
Usage: ${0##*/} [options]

  --services a,b     Only build these images ('prakhya-ai-' prefix optional; see services.conf).
  --tag TAG          Tag for every image (default: the Maven project version; for non-Maven
                     services, the version pinned in the infra umbrella chart).
  --registry REG     Image name prefix (default: ghcr.io/sigirisetti).
  --push             Push images.
  --load-minikube    Load images into the local minikube cluster.
  --deploy           Load into minikube, then install the services with the 'local' environment.
                     Infrastructure must already be installed (install_infra.sh).
                     With --services: only roll out those services' deployments, without Helm.
  --cloud NAME       With --deploy (all services): emulated provider, aws (default), gcp or azure.
  --platforms LIST   For example linux/amd64,linux/arm64 (needs --push and docker buildx).
  --offline          Run Maven offline. Dependencies and base images must already be cached.
EOF
}

fail() {
  printf '%s\n' "$1" >&2
  exit "${2:-1}"
}

run() {
  printf '+' >&2
  printf ' %q' "$@" >&2
  printf '\n' >&2
  "$@"
}

SELECTED=""
TAG="${IMAGE_TAG:-}"
REGISTRY="ghcr.io/sigirisetti"
PUSH=false
LOAD_MINIKUBE=false
DEPLOY=false
CLOUD=""
PLATFORMS=""
MVN_ARGS=(-B)
while [[ $# -gt 0 ]]; do
  case "$1" in
    --services|--tag|--registry|--platforms|--cloud)
      [[ -n "${2:-}" && "$2" != --* ]] || fail "$1 requires a value" 2
      case "$1" in
        --services) SELECTED="$2" ;;
        --tag) TAG="$2" ;;
        --registry) REGISTRY="${2%/}" ;;
        --platforms) PLATFORMS="$2" ;;
        --cloud) CLOUD="$2" ;;
      esac
      shift 2 ;;
    --push) PUSH=true; shift ;;
    --load-minikube) LOAD_MINIKUBE=true; shift ;;
    --deploy) DEPLOY=true; LOAD_MINIKUBE=true; shift ;;
    --offline) MVN_ARGS+=(-o); shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done
[[ "$PUSH" == false || "$LOAD_MINIKUBE" == false ]] || fail "Use either --push or --load-minikube/--deploy" 2
[[ -z "$PLATFORMS" || "$PUSH" == true ]] || fail "--platforms requires --push" 2
[[ -z "$CLOUD" || "$DEPLOY" == true ]] || fail "--cloud requires --deploy" 2
[[ -z "$CLOUD" || -z "$SELECTED" ]] || fail "--cloud applies to a full deployment; drop --services" 2
[[ "$CLOUD" =~ ^(|aws|gcp|azure)$ ]] || fail "--cloud must be aws, gcp or azure" 2
[[ "$DEPLOY" == false || "$REGISTRY" == ghcr.io/sigirisetti ]] || fail "--deploy uses ghcr.io/sigirisetti; drop --registry" 2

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

# 'minikube image load' exits 0 without replacing a tag that a container still uses; 'docker load' moves the tag.
load_minikube() {
  local node_env
  node_env="$(minikube docker-env --shell bash)" || fail "Cannot reach minikube's Docker daemon (is it running?)"
  printf '+ docker save %q | (eval "$(minikube docker-env --shell bash)" && docker load)\n' "$1" >&2
  docker save "$1" | (eval "$node_env" && docker load)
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
[[ "$DEPLOY" == false ]] || commands+=(kubectl)
INSTALL_SERVICES="$REPOS_ROOT/prakhya-ai-infra/scripts/helm/install_services.sh"
if [[ "$DEPLOY" == true && -z "$SELECTED" ]]; then
  commands+=(helm)
  [[ -f "$INSTALL_SERVICES" ]] || fail "Missing deploy script: $INSTALL_SERVICES"
fi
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
  run mvn "${MVN_ARGS[@]}" -f "$REPOS_ROOT/prakhya-ai-platform/pom.xml" \
    -Drevision="$PLATFORM_VERSION" -DskipTests clean install
fi

BUILT=()
for index in "${!NAMES[@]}"; do
  name="${NAMES[index]}"
  directory="$REPOS_ROOT/${REPOSITORIES[index]}"
  version="$TAG"
  if [[ "${TYPES[index]}" == maven ]]; then
    printf '\n=== Packaging %s ===\n' "$name"
    # CI sets the release version as the Maven revision; do the same for version-like tags.
    revision=()
    [[ ! "$TAG" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]] || revision=("-Drevision=$TAG")
    run mvn "${MVN_ARGS[@]}" -f "$directory/pom.xml" "${revision[@]}" -DskipTests clean package
    if [[ -z "$version" ]]; then
      # ${project.version}, as recorded in the jar name.
      for jar in "$directory/target/$name"-[0-9]*.jar; do
        [[ -f "$jar" ]] || fail "No $name-<version>.jar in $directory/target"
        version="${jar##*/"$name"-}"
        version="${version%.jar}"
      done
    fi
  fi
  version="${version:-$(pinned_version "$name")}"
  image="${REGISTRY:+$REGISTRY/}$name:$version"
  BUILT+=("$image")
  printf '\n=== Building %s ===\n' "$image"
  if [[ -n "$PLATFORMS" ]]; then
    run docker buildx build --platform "$PLATFORMS" -t "$image" --push "$directory"
    continue
  fi
  run docker build -t "$image" "$directory"
  [[ "$PUSH" == false ]] || run docker push "$image"
  [[ "$LOAD_MINIKUBE" == false ]] || load_minikube "$image"
done

if [[ "$DEPLOY" == true ]]; then
  printf '\n=== Deploying to minikube ===\n'
  if [[ -z "$SELECTED" ]]; then
    deploy_args=(local)
    [[ -z "$TAG" ]] || deploy_args+=(--tag "$TAG")
    [[ -z "$CLOUD" ]] || deploy_args+=(--cloud "$CLOUD")
    run env REPOS_ROOT="$REPOS_ROOT" bash "$INSTALL_SERVICES" "${deploy_args[@]}"
  fi

  # Helm cannot upgrade one subchart, so selected services only get their deployments rolled out.
  # A rebuilt image can keep its tag, which needs a restart.
  deployments="$(kubectl get deployments --namespace prakhya-ai \
    -o jsonpath='{range .items[*]}{.metadata.name}{range .spec.template.spec.containers[*]}{" "}{.name}{"="}{.image}{end}{"\n"}{end}')"
  missing=""
  for image in "${BUILT[@]}"; do
    found=false
    while read -r deployment containers; do
      for container in $containers; do
        current="${container#*=}"
        [[ "${current%:*}" == "${image%:*}" ]] || continue
        found=true
        if [[ "$current" != "$image" ]]; then
          run kubectl set image "deployment/$deployment" "${container%%=*}=$image" --namespace prakhya-ai
        else
          run kubectl rollout restart "deployment/$deployment" --namespace prakhya-ai
        fi
        [[ -z "$SELECTED" ]] \
          || run kubectl rollout status "deployment/$deployment" --namespace prakhya-ai --timeout 10m
      done
    done <<< "$deployments"
    [[ "$found" == true ]] || missing+=" $image"
  done
  [[ -z "$SELECTED" || -z "$missing" ]] \
    || fail "No deployment runs:$missing. Install the services first: build-images.sh --deploy"
fi
