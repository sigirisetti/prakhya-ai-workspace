# prakhya-ai-workspace

Optional local workspace manifest for the multi-repo prakhya.ai platform. It is not a deployable repository and contains no source-of-truth code; each repository remains independently owned and released.

## Set up

```bash
./clone-all.sh
```

Set `GITHUB_ORG` if the repositories are hosted outside `sigirisetti`. Configure Maven credentials for GitHub Packages before compiling service repositories.

By default repositories are cloned into this directory. Both scripts honour `REPOS_ROOT`; `build-all.sh` additionally falls back to the parent directory when the repositories are checked out as siblings of this workspace (the layout of the `prakhya.ai` umbrella checkout).

## Build all Java repositories

```bash
./build-all.sh
```

This installs the platform artifacts locally, then verifies each Java service and SOW reactor. The command intentionally skips test execution for a quick compile/build check; run a service’s normal `mvn verify` to execute its tests. Set `PLATFORM_VERSION` to match service POM parent pins after the first platform release. The Python agent, Angular UI, and Liquibase repository have their own workflows and are not included in this Maven build.