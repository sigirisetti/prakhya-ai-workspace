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

This installs the platform artifacts locally, then verifies each Java service, always from a clean `target/` directory. By default, test execution is skipped for a quick compile/build check. `--run-tests` omits `-DskipTests` and runs the normal test lifecycle across the platform and all listed Java services. Set `PLATFORM_VERSION` to match service POM parent pins after the first platform release. The Python agent, Angular UI, and Liquibase repository have their own workflows and are not included in this Maven build.

## Build all container images

```bash
./prakhya-ai-workspace/build-images.sh                          # all images, local Docker daemon
./prakhya-ai-workspace/build-images.sh --deploy                 # build and deploy locally with GCP
./prakhya-ai-workspace/build-images.sh --services api,ui --tag 1.2.0 --push
```

Requires JDK 25, Maven 3.9+ and Docker. Images are cloud-neutral and built from each repository's Dockerfile, as in CI (`spring-boot:build-image` is disabled); the services are listed in `services.conf`. A full `--deploy` defaults to GCP; use `--cloud aws` or `--cloud azure` to select another provider. Images are named `ghcr.io/sigirisetti/<artifactId>:<version>`. Without `--tag`, Java images use `${project.version}`; UI and agent use the version pinned in the infra umbrella chart. Run with `--help` for all options, and see [local](../prakhya-ai-docs/Build-and-Deploy/03-Local-Deployment.md) and [cloud](../prakhya-ai-docs/Build-and-Deploy/04-Cloud-Deployment.md) deployment.

The graph database API is a platform library hosted by the knowledge-graph service; it has no separate image.

## Remove local container images

```bash
./prakhya-ai-workspace/remove-images.sh --dry-run  # preview matching image tags
```
```bash
./prakhya-ai-workspace/remove-images.sh
```

This removes tagged Prakhya service images from the current Docker daemon, including legacy service names and the project's GCP, AWS, Azure, and GHCR registry tags. It does not remove registry images, untagged images, infrastructure images, or containers. Docker may refuse to remove an image used by a container; remove the dependent container and rerun the script. Failures are reported and produce a nonzero exit status.