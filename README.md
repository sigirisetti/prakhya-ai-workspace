# prakhya-ai-workspace

Optional local workspace manifest for the multi-repo prakhya.ai platform. It is not a deployable repository and contains no source-of-truth code; each repository remains independently owned and released.

## Set up

```bash
./clone-all.sh
```

Set `GITHUB_ORG` if the repositories are hosted outside `sigirisetti`. Configure Maven credentials for GitHub Packages before compiling service repositories.

By default repositories are cloned into this directory. The scripts honour `REPOS_ROOT`; the build scripts additionally fall back to the parent directory when the repositories are checked out as siblings of this workspace (the layout of the `prakhya.ai` umbrella checkout).

## Build all Java repositories

```bash
./prakhya-ai-workspace/build-all.sh            # default: skip test execution
```
```bash
./prakhya-ai-workspace/build-all.sh --run-tests
```
```bash
./prakhya-ai-workspace/build-all.sh --skip-tests
```

This installs the platform artifacts locally, then verifies each Java service. By default, test execution is skipped for a quick compile/build check. `--run-tests` omits `-DskipTests` and runs the normal test lifecycle across the platform and all listed Java services. Set `PLATFORM_VERSION` to match service POM parent pins after the first platform release. The Python agent, Angular UI, and Liquibase repository have their own workflows and are not included in this Maven build.

## Build all container images

```bash
./prakhya-ai-workspace/build-images.sh local  # default
```
```bash
./prakhya-ai-workspace/build-images.sh gcp
```

Requires JDK 25, Maven 3.9+, Docker with a running daemon, and access to the buildpack builder and Docker base images. The script installs the platform first, skips Maven tests, and builds the Java services, SOW, custom Tika, Python agent, and Angular UI. Spring Boot images use buildpacks; Tika, the agent, and the UI use their Dockerfiles. The service template, SQL migrations, infrastructure, and shared libraries are not deployable service images.

The graph database API is a platform library hosted by the knowledge-graph service; it has no separate image.

Local images are tagged `prakhya-ai-api:1.0.0` and so on; GCP images use the prefix `us-central1-docker.pkg.dev/prakhya-ai/prakhya-ai/`. Set `IMAGE_TAG` to override `1.0.0`, and `PLATFORM_VERSION` to match the service parent pins. Images are built into the local Docker daemon, not pushed; authenticate and push them separately if needed. The Maven profile controls build settings and image naming here, not the application's runtime Spring profile.

## Remove local container images

```bash
./prakhya-ai-workspace/remove-images.sh --dry-run  # preview matching image tags
```
```bash
./prakhya-ai-workspace/remove-images.sh
```

This removes tagged Prakhya service images from the current Docker daemon, including legacy service names and the project's GCP, AWS, Azure, and GHCR registry tags. It does not remove registry images, untagged images, infrastructure images, or containers. Docker may refuse to remove an image used by a container; remove the dependent container and rerun the script. Failures are reported and produce a nonzero exit status.