# Generic Debian Package Builder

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

| Setting                | What to configure                                                                                                                                                                        |
| ---------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `UPSTREAM_REPOSITORY`  | Public GitHub `owner/repository` that publishes your upstream releases                                                                                                                   |
| `DEB_ARCHITECTURES`    | Comma-separated build targets used by daily checks and tag pushes, such as `amd64,arm64`                                                                                                 |
| `TARGET_DISTRIBUTIONS` | Comma-separated Docker images (such as `debian:bookworm-slim,debian:trixie-slim,ubuntu:noble,ubuntu:resolute`) or `codename=image` overrides (such as `noble=ubuntu:24.04`) to build for |
| `DEB_PACKAGE_NAME`     | Valid Debian package name, such as `my-app`                                                                                                                                              |
| `DEB_SOURCE_DIR`       | Payload directory created by your build step; defaults to `payload`                                                                                                                      |
| `DEB_REVISION`         | Debian packaging revision; usually `1` (defaults to `1` when the input is unset)                                                                                                         |
| `DEB_MAINTAINER`       | Maintainer name and email                                                                                                                                                                |
| `DEB_DESCRIPTION`      | Short package description                                                                                                                                                                |
| `DEB_DESCRIPTION_LONG` | Extended package description                                                                                                                                                             |
| `DEB_HOMEPAGE`         | Project homepage                                                                                                                                                                         |
| `DEB_DEPENDS`          | Required runtime packages, written to Debian's `Depends` field                                                                                                                           |
| `DEB_RECOMMENDS`       | Optional recommended runtime packages, written to `Recommends`                                                                                                                           |

The workflow creates one matrix job per selected architecture and distribution. `amd64` runs on `ubuntu-24.04`, and `arm64` runs on `ubuntu-24.04-arm`; each job builds natively inside the selected Debian/Ubuntu container. Set `DEB_ARCHITECTURES` to `amd64`, `arm64`, or `amd64,arm64`, and set `TARGET_DISTRIBUTIONS` to a comma-separated list of Docker images with tags (such as `debian:bookworm-slim` or `ubuntu:noble`) or explicit `codename=image` overrides (such as `noble=ubuntu:24.04` or `bookworm=debian:bookworm-slim@sha256:...`). For tagged images, the package codename is derived from the tag with any trailing `-slim` removed; numeric tags, custom tags, and image digests require `codename=image`. Derived codenames must match `^[a-z0-9][a-z0-9+.-]*$`. Use `all` for architecture-independent packages; it cannot be combined with `amd64` or `arm64`.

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

The standard GitHub-hosted `ubuntu-24.04-arm` runner is available for public repositories. Private repositories need an eligible ARM64 larger runner or should remove `arm64` from the configured/selected targets. There is no hardcoded list of supported distributions: add any Debian or Ubuntu container image to `TARGET_DISTRIBUTIONS` (using `codename=image` when the image tag is not the desired codename or when pinning by digest). Each build job records the distribution label from `/etc/os-release` (`PRETTY_NAME` and `VERSION_CODENAME`) in a `dist/distro-<distro>-<arch>.info` file inside its workflow artifact; the publish job reads those labels for the release notes (falling back to the codename if unavailable) and uploads only the `.deb` packages and `.sha256` checksums to the GitHub Release. Packages include the distribution codename in their Debian version suffix.

Scheduled checks use GitHub's `releases/latest` API: the upstream must publish GitHub Releases, and drafts and prereleases are not selected. The example is configured for public upstream repositories. For a private upstream, adapt authentication to provide access. If no upstream release is available, the workflow fails rather than selecting a tag silently.

## Configure this repository's distro variants

The built-in daily and manual release workflows read `TARGET_DISTRIBUTIONS` from `package.env`. Set it to a comma-separated list of distribution entries to control which distro variants are built:

```bash
TARGET_DISTRIBUTIONS="${TARGET_DISTRIBUTIONS:-debian:bookworm-slim,debian:trixie-slim,ubuntu:noble,ubuntu:resolute}"
```

There is no hardcoded allowlist of codenames; entries are comma-separated and must not duplicate a codename:

- **Tagged Docker images** (for example, `debian:bookworm-slim` or `ubuntu:noble`): the codename is derived from the tag with any trailing `-slim` removed.
- **`codename=image` overrides** (for example, `noble=ubuntu:24.04` or `bookworm=debian:bookworm-slim@sha256:...`): required for numeric tags, custom tags, or image digests.
- **Plain codenames** (for example, `bookworm`): accepted by the release-notes script, though container-based workflows that resolve images directly require an image tag or `codename=image` override.

Each codename must match `^[a-z0-9][a-z0-9+.-]*$` (the same validation used by `scripts/build-local-deb.sh`). Each selected target gets packages for the selected architecture(s), with the codename in the Debian version suffix (for example, `~noble`). Release notes are generated from package metadata in `package.env`, including its descriptions, maintainer, homepage, section, priority, and the configured distro list. Distribution labels are read from `dist/distro-*.info` (or `DISTRO_INFO_DIR` when overridden); if no metadata file is present, labels fall back to `<ImageFamily> (<codename>)` when an image reference is provided, or to `<codename>` otherwise.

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
  --homepage "[https://example.com](https://example.com)" \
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
