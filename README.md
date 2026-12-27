# Generic Debian Package Builder

[![CI](https://github.com/Brozi/make-deb/actions/workflows/ci.yml/badge.svg)](https://github.com/Brozi/make-deb/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

Reusable GitHub Actions workflow and packaging script for building Debian packages (`.deb`) across multiple Debian/Ubuntu releases and publishing them to GitHub Releases. The workflow can check for upstream releases daily, run on demand, or build when you push a version tag. You provide a small script that compiles and stages your application; this repository handles the release resolution, build matrix, packaging, verification, and release publication.

Key files:

- [`.github/workflows/reusable-release-deb.yml`](.github/workflows/reusable-release-deb.yml) is the reusable `workflow_call` workflow referenced by package repositories.
- [`scripts/build-local-deb.sh`](scripts/build-local-deb.sh) packages a staged filesystem tree (called automatically by the reusable workflow, and usable standalone for local builds).
- [`.github/workflows/release-deb.yml.example`](.github/workflows/release-deb.yml.example) is a minimal caller workflow showing how a package repository invokes the reusable workflow.

To spin up a new package repository quickly without copying boilerplate by hand, start from the companion starter repository (`Brozi/make-deb-template`) and adjust its two package files.

## Set up a package repository

A downstream package repository only needs two files:

1. **`.github/workflows/release-deb.yml`** — a thin caller workflow defining triggers, `permissions: contents: write`, and your package metadata.
2. **`scripts/build-upstream.sh`** (or another path passed via `build_script`) — the commands that build the checked-out upstream source and stage files into `$DEB_SOURCE_DIR`.

You do not need to copy `scripts/build-local-deb.sh` into downstream repositories; the reusable workflow checks out `Brozi/make-deb` into `.make-deb/` at the exact ref/SHA being executed (`job.workflow_repository` and `job.workflow_sha`).

### 1. Create the caller workflow

Save the following as `.github/workflows/release-deb.yml` in your package repository:

```yaml
name: Build and publish Debian package

on:
  schedule:
    - cron: "0 4 * * *"
  workflow_dispatch:
    inputs:
      release_tag:
        description: "Upstream release tag to package (leave empty for latest)"
        required: false
        type: string
      revision:
        description: "Debian packaging revision"
        required: false
        type: string
        default: "1"
      architectures:
        description: "Override targets: amd64, arm64, or all (leave empty for repo default)"
        required: false
        type: string
      force_build:
        description: "Rebuild and update the release even if it already exists"
        required: false
        type: boolean
        default: false
  push:
    tags:
      - "v*"

jobs:
  release:
    permissions:
      contents: write
    uses: Brozi/make-deb/.github/workflows/reusable-release-deb.yml@main
    with:
      upstream_repository: "owner/repo"
      package_name: "my-app"
      maintainer: "Your Name <you@example.com>"
      description: "Short one-line Debian package description"
      release_tag: ${{ inputs.release_tag || '' }}
      revision: ${{ inputs.revision || '1' }}
      architectures: ${{ inputs.architectures || '' }}
      force_build: ${{ inputs.force_build || false }}
```

Keep `permissions: contents: write` on the calling job—reusable workflows cannot elevate permissions above what the caller grants. Keep the `|| ''`, `|| '1'`, and `|| false` fallbacks so `schedule` and `push` events pass valid types.

Pin to a tag or commit SHA instead of `@main` if you prefer controlled upgrades instead of tracking the latest changes automatically.

### 2. Workflow inputs

| Input                   | Required | Default                                                                | Purpose                                                                                                      |
| ----------------------- | -------- | ---------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------ |
| `upstream_repository`   | Yes      | —                                                                      | Public GitHub `owner/repository` publishing upstream releases                                                |
| `package_name`          | Yes      | —                                                                      | Valid Debian package name, such as `my-app`                                                                  |
| `maintainer`            | Yes      | —                                                                      | Maintainer name and email                                                                                    |
| `description`           | Yes      | —                                                                      | Short one-line Debian package description                                                                    |
| `description_long`      | No       | `""`                                                                   | Extended package description (omitted from `DEBIAN/control` and release notes when empty or whitespace-only) |
| `homepage`              | No       | `""`                                                                   | Project homepage URL (omitted when empty or whitespace-only)                                                 |
| `depends`               | No       | `""`                                                                   | Required runtime packages (`Depends` control field)                                                          |
| `recommends`            | No       | `""`                                                                   | Optional recommended runtime packages (`Recommends` control field)                                           |
| `source_dir`            | No       | `payload`                                                              | Staged payload directory created by `build_script`                                                           |
| `target_distributions`  | No       | `debian:bookworm-slim,debian:trixie-slim,ubuntu:noble,ubuntu:resolute` | Comma-separated Docker images or `codename=image` overrides                                                  |
| `default_architectures` | No       | `amd64,arm64`                                                          | Comma-separated targets used when `architectures` is empty                                                   |
| `release_tag`           | No       | `""`                                                                   | Upstream release tag to package (empty for latest; ignored on tag pushes)                                    |
| `revision`              | No       | `1`                                                                    | Debian packaging revision                                                                                    |
| `architectures`         | No       | `""`                                                                   | Override targets for a run: `amd64`, `arm64`, or `all`                                                       |
| `force_build`           | No       | `false`                                                                | Rebuild and replace release assets even if the tag already exists                                            |
| `build_script`          | No       | `scripts/build-upstream.sh`                                            | Path in the caller repository to the build and staging script                                                |

### 3. Dynamic distribution targets (`target_distributions`)

There is no hardcoded distribution allowlist. Each matrix job builds natively inside the Docker image specified in `target_distributions`:

- **Image with tag:** entries such as `debian:bookworm-slim` or `ubuntu:noble` derive the Debian version suffix from the image tag with any trailing `-slim` stripped (producing `~bookworm` and `~noble`).
- **Explicit override (`codename=image`):** use this whenever you want a custom codename or need to pin by digest, such as `noble=ubuntu:24.04` or `noble=ubuntu@sha256:<digest>`. Entries containing `@` digests or missing a tag must use `codename=image`.
- **Validation:** derived codenames must match `^[a-z0-9][a-z0-9+.-]*$`, and duplicate codenames within the same architecture are rejected.
- **Release note labels:** after packaging, each build job reads `PRETTY_NAME` and `VERSION_CODENAME` from `/etc/os-release` inside the container and stores them in `dist/distro-<distro>-<arch>.info`. Release notes display those detected names automatically.

`amd64` runs on `ubuntu-24.04`, and `arm64` runs on `ubuntu-24.04-arm`. Use `all` for architecture-independent packages; it cannot be combined with `amd64` or `arm64`.

### 4. Add your build script (`scripts/build-upstream.sh`)

Before calling your script, the reusable workflow:

1. Checks out your packaging repository at the workspace root.
2. Installs `ca-certificates`, `dpkg-dev`, `git`, `xz-utils`, and `curl` inside the target distribution container.
3. Checks out `Brozi/make-deb` into `.make-deb/`.
4. Checks out the selected upstream release tag into `upstream/`.

Your script receives these environment variables:

| Variable           | Value                                                            |
| ------------------ | ---------------------------------------------------------------- |
| `PACKAGE_VERSION`  | Upstream release version without a leading `v`                   |
| `RELEASE_TAG`      | Selected upstream release tag                                    |
| `DEB_ARCH`         | Matrix architecture (`amd64`, `arm64`, or `all`)                 |
| `DEB_DISTRO`       | Derived distribution codename (for example, `noble`)             |
| `DEB_SOURCE_DIR`   | Staging directory configured by `source_dir` (default `payload`) |
| `DEB_PACKAGE_NAME` | Package name configured by `package_name`                        |

Install the compilers and `-dev` libraries your application needs inside `scripts/build-upstream.sh` so dynamically linked binaries link against the target distribution's libraries. Then build from `upstream/` and stage files into `$DEB_SOURCE_DIR`:

```bash
#!/usr/bin/env bash
set -euo pipefail

apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends build-essential

rm -rf "${DEB_SOURCE_DIR}"
(
  cd upstream
  ./configure --prefix=/usr
  make
  make DESTDIR="${GITHUB_WORKSPACE}/${DEB_SOURCE_DIR}" install
)
```

A typical staged payload looks like this:

```text
payload/
├── usr/
│   ├── bin/
│   │   └── my-app
│   └── share/doc/my-app/README
└── etc/my-app.conf
```

`payload/usr/bin/my-app` is installed as `/usr/bin/my-app`. Ensure executables have executable permissions, and do not include a `DEBIAN/` directory—`build-local-deb.sh` generates package metadata for you.

### 5. Allow the workflow to publish releases

In your package repository, enable GitHub Actions and allow workflows write permissions (`contents: write`) under **Settings > Actions > General > Workflow permissions**. Commit the workflow to the default branch for the daily schedule to run.

### 6. Test with a manual run

Open **Actions**, select the release workflow, and click **Run workflow**. Leave `release_tag` empty for the latest upstream release (or enter a specific tag), leave `architectures` empty to use `default_architectures` (or override it), and check `force_build` if you want to rebuild and replace assets on an existing release. Publication waits until every distribution/architecture job succeeds, verifies every checksum, and uploads all `.deb` and `.sha256` files together.

## Workflow triggers and behavior

- **Daily schedule:** checks the latest published GitHub Release in `upstream_repository` via `releases/latest` (drafts and prereleases are ignored). Builds and publishes if that release tag does not already exist in the packaging repository.
- **Manual run (`workflow_dispatch`):** builds the latest release or a chosen tag for the selected or default architectures. `force_build` controls whether an existing release is rebuilt and updated.
- **Version tag push:** pushing a tag matching `v*` triggers a build for that exact tag using `default_architectures` and `target_distributions`.

The upstream release tag is also used as the release tag in the packaging repository. The standard GitHub-hosted `ubuntu-24.04-arm` runner is available for public repositories; private repositories need an eligible ARM64 runner or should set `default_architectures: "amd64"`.

Checking out `.make-deb/` uses the default `GITHUB_TOKEN`, which works automatically while `Brozi/make-deb` is public. If this repository is ever made private, add a secret input to `reusable-release-deb.yml` with a read token and pass it to the `.make-deb` checkout step.

## What the builder packages

[`scripts/build-local-deb.sh`](scripts/build-local-deb.sh) packages the contents of a staged payload directory; it does not compile your application.

| Option               | Purpose                                                | Default    |
| -------------------- | ------------------------------------------------------ | ---------- |
| `--name`             | Debian package name                                    | Required   |
| `--version`          | Upstream version                                       | Required   |
| `--source-dir`       | Staged payload directory                               | Required   |
| `--arch`             | Debian architecture                                    | `all`      |
| `--revision`         | Debian package revision                                | `1`        |
| `--distro`           | Distribution codename to append to the package version | Empty      |
| `--out-dir`          | Output directory                                       | `dist`     |
| `--maintainer`       | Maintainer name and email                              | Required   |
| `--description`      | Short package description                              | Required   |
| `--description-long` | Long/extended package description                      | Empty      |
| `--section`          | Debian package section                                 | `utils`    |
| `--priority`         | Debian package priority                                | `optional` |
| `--homepage`         | Project homepage                                       | Empty      |
| `--depends`          | Required runtime packages (`Depends`)                  | Empty      |
| `--recommends`       | Recommended runtime packages (`Recommends`)            | Empty      |

`--description-long`, `--homepage Generic Debian Package Builder

[![CI](https://github.com/Brozi/make-deb/actions/workflows/ci.yml/badge.svg)](https://github.com/Brozi/make-deb/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

Use GitHub Actions to build Debian packages (`.deb`) and publish them to GitHub Releases. The example workflow can check for upstream releases daily, run on demand, or build when you push a version tag. You provide the commands that build your application; the included builder packages the staged files.

Reusable files:

- [`scripts/build-local-deb.sh`](scripts/build-local-deb.sh) packages a staged filesystem tree.
- [`.github/workflows/release-deb.yml.example`](.github/workflows/release-deb.yml.example) is a configurable workflow template for building and publishing packages.

## Set up GitHub Actions

### 1. Add the reusable files

Copy `scripts/build-local-deb.sh` and `.github/workflows/release-deb.yml.example` into your project, keeping the builder at `scripts/build-local-deb.sh`. Rename the workflow example to `.github/workflows/release-deb.yml`; GitHub only runs workflow files with a `.yml` or `.yaml` extension.

### 2. Configure your package and upstream

Edit the `env` values near the top of the workflow:

| Setting                | What to configure                                                                              |
| ---------------------- | ---------------------------------------------------------------------------------------------- |
| `UPSTREAM_REPOSITORY`  | Public GitHub `owner/repository` that publishes your upstream releases                         |
| `DEB_ARCHITECTURES`    | Comma-separated build targets used by daily checks and tag pushes, such as `amd64,arm64`       |
| `TARGET_DISTRIBUTIONS` | Comma-separated Debian/Ubuntu codenames to build for, such as `bookworm,trixie,noble,resolute` |
| `DEB_PACKAGE_NAME`     | Valid Debian package name, such as `my-app`                                                    |
| `DEB_SOURCE_DIR`       | Payload directory created by your build step; defaults to `payload`                            |
| `DEB_REVISION`         | Debian packaging revision, usually `1`                                                         |
| `DEB_MAINTAINER`       | Maintainer name and email                                                                      |
| `DEB_DESCRIPTION`      | Short package description                                                                      |
| `DEB_DESCRIPTION_LONG` | Extended package description                                                                   |
| `DEB_HOMEPAGE`         | Project homepage                                                                               |
| `DEB_DEPENDS`          | Required runtime packages, written to Debian's `Depends` field                                 |
| `DEB_RECOMMENDS`       | Optional recommended runtime packages, written to `Recommends`                                 |

The workflow creates one matrix job per selected architecture and distribution. `amd64` runs on `ubuntu-24.04`, and `arm64` runs on `ubuntu-24.04-arm`; each job builds natively inside the selected Debian/Ubuntu container. Set `DEB_ARCHITECTURES` to `amd64`, `arm64`, or `amd64,arm64` and `TARGET_DISTRIBUTIONS` to a comma-separated list of supported codenames. Use `all` for architecture-independent packages; it cannot be combined with `amd64` or `arm64`.

### 3. Add your build and staging commands

The workflow checks out both your packaging repository and the selected upstream release. The upstream source is checked out at `upstream/`; the workflow does not compile it or stage its files for you. Replace the placeholder commands in the **Build and stage application** step so it builds the checked-out source and creates `DEB_SOURCE_DIR`.

Each build runs inside the selected distribution's container on a native architecture runner. Install the compiler and development libraries your application needs in the **Build and stage application** step so dynamically linked binaries use that distribution's libraries. The generated package version includes the distro suffix, such as `~noble`.

The `PACKAGE_VERSION` environment variable is set to the upstream release version without a leading `v`, and the selected upstream tag is checked out into `upstream/`. `DEB_ARCH` and `DEB_DISTRO` identify the matrix job's architecture and distribution. The build step runs from the packaging repository root by default. If your build system supports `DESTDIR`, you can build from the checked-out source and stage directly into the payload:

```yaml
- name: Build and stage application
  working-directory: upstream
  env:
    PACKAGE_VERSION: ${{ needs.resolve-release.outputs.package_version }}
    DEB_ARCH: ${{ matrix.architecture }}
    DEB_DISTRO: ${{ matrix.distro }}
  run: |
    ./configure --prefix=/usr
    make
    make DESTDIR="$GITHUB_WORKSPACE/payload" install
```

Adapt the build commands to your project; not every project supports `DESTDIR`. A typical payload might look like:

```text
payload/
├── usr/
│   ├── bin/
│   │   └── my-app
│   └── share/doc/my-app/README
└── etc/my-app.conf
```

`payload/usr/bin/my-app` will be installed as `/usr/bin/my-app`. Ensure executables have executable permissions. Do not include a `DEBIAN` directory; the builder creates package metadata.

### 4. Allow the workflow to publish releases

The workflow requests `contents: write` permission to upload packages to GitHub Releases. Enable Actions in the repository and ensure its Actions settings allow workflows to have write permissions. The workflow must be committed to the default branch for its daily schedule to run.

### 5. Test with a manual run

Open the repository's **Actions** tab, select the release workflow, and choose **Run workflow**. Leave `release_tag` empty to use the latest upstream release, or enter a specific tag. Set `architectures` to a comma-separated selection such as `amd64`, `arm64`, or `amd64,arm64`; choose `all` for architecture-independent content. Configure `TARGET_DISTRIBUTIONS` in the workflow for the distributions to build. Check `force_build` to rebuild and replace assets when that release already exists in your packaging repository. Publication waits for all selected architecture/distribution jobs to succeed and then uploads their packages together.

Review the run summary and release assets. Confirm that the package installs and contains the expected files before relying on the daily schedule.

## Workflow triggers and behavior

The example workflow supports:

- **Daily schedule:** Runs at 04:00 UTC and checks the latest published GitHub Release in `UPSTREAM_REPOSITORY`. If that tag does not already have a release in your packaging repository, the workflow builds the package and publishes it.
- **Manual run:** Builds the latest upstream release or a specified tag for the selected `architectures` and configured `TARGET_DISTRIBUTIONS`. `force_build` controls whether an existing release is rebuilt and its assets replaced.
- **Version tag push:** Pushing a tag matching `v*` runs a build for that tag using `DEB_ARCHITECTURES` and `TARGET_DISTRIBUTIONS`. Adjust the workflow's tag filter if your project uses a different convention.

The upstream release tag is also used as the release tag in the packaging repository. Choose a release strategy that avoids collisions with other tags in that repository.

The standard GitHub-hosted `ubuntu-24.04-arm` runner is available for public repositories. Private repositories need an eligible ARM64 larger runner or should remove `arm64` from the configured/selected targets. Supported distribution codenames are `bookworm`, `trixie`, `noble`, and `resolute`; edit the workflow's image mapping to add another. Packages include the distribution codename in their Debian version suffix.

Scheduled checks use GitHub's `releases/latest` API: the upstream must publish GitHub Releases, and drafts and prereleases are not selected. The example is configured for public upstream repositories. For a private upstream, adapt authentication to provide access. If no upstream release is available, the workflow fails rather than selecting a tag silently.

## Configure this repository's distro variants

The built-in daily and manual release workflows read `TARGET_DISTRIBUTIONS` from `package.env`. Set it to a comma-separated list of supported codenames to control which distro variants are built:

```bash
TARGET_DISTRIBUTIONS="${TARGET_DISTRIBUTIONS:-bookworm,trixie,noble,resolute}"
```

Supported values are `bookworm`, `trixie`, `noble`, and `resolute`. Each selected target gets packages for the selected architecture(s), with the codename in the Debian version suffix (for example, `~noble`). Release notes are generated from package metadata in `package.env`, including its descriptions, maintainer, homepage, section, priority, and the configured distro list.

## What the builder packages

[`scripts/build-local-deb.sh`](scripts/build-local-deb.sh) packages the contents of a payload directory; it does not compile your application. It accepts these options:

| Option               | Purpose                                                                      | Default    |
| -------------------- | ---------------------------------------------------------------------------- | ---------- |
| `--name`             | Debian package name                                                          | Required   |
| `--version`          | Upstream version                                                             | Required   |
| `--source-dir`       | Staged payload directory                                                     | Required   |
| `--arch`             | Debian architecture                                                          | `all`      |
| `--revision`         | Debian package revision                                                      | `1`        |
| `--distro`           | Distribution codename to append to the package version                       | Empty      |
| `--out-dir`          | Output directory                                                             | `dist`     |
| `--maintainer`       | Maintainer name and email                                                    | Required   |
| `--description`      | Short package description                                                    | Required   |
| `--description-long` | Long/extended package description                                            | Empty      |
| `--section`          | Debian package section                                                       | `utils`    |
| `--priority`         | Debian package priority                                                      | `optional` |
| `--homepage`         | Project homepage                                                             | Empty      |
| `--depends`          | Required runtime packages (`Depends`; sometimes called "Requires" elsewhere) | Empty      |
| `--recommends`       | Recommended runtime packages (`Recommends`)                                  | Empty      |

The example workflow passes `DEB_DEPENDS` and `DEB_RECOMMENDS` to the builder. Set either to a comma-separated list using Debian control-file syntax, for example `libc6 (>= 2.31), curl`. Debian calls the required dependency field `Depends`; it does not have a `Requires` control field. `Recommends` lists packages that are suggested but not strictly required.

The builder creates an xz-compressed package and a SHA-256 checksum sidecar. The workflow verifies the package and checksum before publishing both as release assets.

## Optional: build locally

Local builds are useful for testing your payload before enabling the workflow. On Debian or Ubuntu, install the packaging tools:

```bash
sudo apt-get update
sudo apt-get install -y dpkg-dev xz-utils
```

Stage an already-built executable, then run the builder:

```bash
mkdir -p payload/usr/bin
install -m 0755 path/to/my-app payload/usr/bin/my-app

./scripts/build-local-deb.sh \
  --name my-app \
  --version 1.2.3 \
  --source-dir payload \
  --arch amd64 \
  --revision 1 \
  --maintainer "Your Name <you@example.com>" \
  --description "A short description of my application" \
  --homepage "https://example.com" \
  --out-dir dist
```

This creates `dist/my-app_1.2.3-1_amd64.deb` and its `.sha256` sidecar. Inspect and verify them with:

```bash
dpkg-deb --info dist/my-app_1.2.3-1_amd64.deb
dpkg-deb --contents dist/my-app_1.2.3-1_amd64.deb
(cd dist && sha256sum --check my-app_1.2.3-1_amd64.deb.sha256)
```

Run `./scripts/build-local-deb.sh --help` for the full CLI and environment-variable options.

## License

This project is released under the [MIT License](LICENSE). Packages created with the builder retain the licenses of their included software; include the relevant license notices in your payload.
