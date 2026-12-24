# Generic Debian Package Builder

[![CI](https://github.com/Brozi/make-deb/actions/workflows/ci.yml/badge.svg)](https://github.com/Brozi/make-deb/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

Build Debian packages (`.deb`) from application files you have already built, and optionally publish them to GitHub Releases. The reusable parts are:

- [`scripts/build-local-deb.sh`](scripts/build-local-deb.sh), which packages a staged filesystem tree.
- [`.github/workflows/release-deb.yml.example`](.github/workflows/release-deb.yml.example), a configurable GitHub Actions workflow for version tags and daily upstream release monitoring.

The build script does not compile your application. You provide build commands and stage the resulting files into a directory with the paths they should have after installation.

## Requirements

On Debian or Ubuntu, install the package tools:

```bash
sudo apt-get update
sudo apt-get install -y dpkg-dev xz-utils
```

The builder also uses Bash and standard GNU utilities, which are available on GitHub-hosted Ubuntu runners.

## Prepare a package payload

The payload directory is the root of the installed filesystem. Place files under the paths where users should find them after installing the package:

```text
payload/
├── usr/
│   ├── bin/
│   │   └── my-app
│   └── share/
│       └── doc/
│           └── my-app/
│               └── README
└── etc/
    └── my-app.conf
```

For example, `payload/usr/bin/my-app` is installed as `/usr/bin/my-app`. Preserve executable permissions on programs and scripts. Do not add a `DEBIAN` directory to the payload; the builder creates package metadata itself.

To stage an already-built executable:

```bash
mkdir -p payload/usr/bin
install -m 0755 path/to/my-app payload/usr/bin/my-app
```

If your application has its own build process, run it first, then copy or install its outputs into `payload`. For example, projects that support `DESTDIR` may use:

```bash
./configure --prefix=/usr
make
make DESTDIR="$PWD/payload" install
```

Adapt those commands to your project; not every build system supports `DESTDIR`.

## Build a package locally

Run the builder with package identity, version, payload directory, and maintainer details:

```bash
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

The generated files will be:

```text
dist/
├── my-app_1.2.3-1_amd64.deb
└── my-app_1.2.3-1_amd64.deb.sha256
```

Use `--arch all` for architecture-independent files such as scripts, data, or documentation. For compiled binaries, set the Debian architecture that the binary targets, such as `amd64` or `arm64`. This command builds one architecture at a time.

The package name and version must follow Debian's naming rules. The version in the filename is `<version>-<revision>`; increase the revision when republishing the same upstream version with packaging-only changes.

### Package metadata and options

The builder accepts these options:

| Option | Purpose | Default |
| --- | --- | --- |
| `--name` | Debian package name | Required |
| `--version` | Upstream version | Required |
| `--source-dir` | Staged payload directory | Required |
| `--arch` | Debian architecture, for example `all` or `amd64` | `all` |
| `--revision` | Debian package revision | `1` |
| `--out-dir` | Output directory | `dist` |
| `--maintainer` | Maintainer name and email | Required |
| `--description` | Short package description | Required |
| `--section` | Debian package section | `utils` |
| `--priority` | Debian package priority | `optional` |
| `--homepage` | Project homepage | Empty |
| `--depends` | Comma-separated Debian runtime dependencies | Empty |

Each setting can also be supplied through the corresponding environment variable. Run `./scripts/build-local-deb.sh --help` for the complete list. For example:

```bash
PACKAGE_NAME=my-app \
PACKAGE_VERSION=1.2.3 \
SOURCE_DIR=payload \
PACKAGE_ARCH=all \
MAINTAINER="Your Name <you@example.com>" \
DESCRIPTION="A short description of my application" \
./scripts/build-local-deb.sh --out-dir dist
```

Dependencies use Debian control-file syntax, for example `libc6 (>= 2.31), curl`.

## Set up this repository for your application

You can use this repository as a starting point or copy the reusable builder and workflow into an existing project.

1. **Add the builder.** Keep `scripts/build-local-deb.sh` in your repository. It only packages files; it does not download or compile your application.
2. **Create a staging step.** Add commands to build your application and populate the directory configured by `DEB_SOURCE_DIR`. The directory must contain the final install paths (for example, `payload/usr/bin/my-app`).
3. **Set package details.** In the workflow, configure `DEB_PACKAGE_NAME`, `DEB_SOURCE_DIR`, `DEB_ARCH`, `DEB_REVISION`, `DEB_MAINTAINER`, `DEB_DESCRIPTION`, and `DEB_HOMEPAGE`. Use valid Debian metadata and choose an architecture matching the files you stage.
4. **Add release automation if wanted.** Copy `.github/workflows/release-deb.yml.example` to `.github/workflows/release-deb.yml`, configure its upstream repository, and replace the sample build-and-stage step with your application's actual commands.
5. **Allow release publishing.** The workflow requests `contents: write`. Ensure GitHub Actions is enabled and that repository workflow permissions allow the workflow to create releases.
6. **Test before relying on the schedule.** Run the workflow manually with a known upstream tag, check the package contents, and verify that the generated release assets are correct.

The workflow checks out the packaging repository. Your build-and-stage step is responsible for obtaining the upstream source or binaries for `PACKAGE_VERSION`, building them, and staging them. The checkout does not automatically download the upstream project's source.

## Daily upstream release workflow

The example workflow supports three ways to start:

- **Daily schedule:** At 04:00 UTC, it checks the latest published release in `UPSTREAM_REPOSITORY`. If that tag does not already have a release in the packaging repository, it builds and publishes one.
- **Manual run:** In the Actions tab, run the workflow with no `release_tag` to use the latest upstream release, or enter a specific tag. Set `force_build` to replace assets for a release that already exists.
- **Version tag push:** Pushing a tag matching `v*` runs a build for that tag. Adjust the filter in the workflow if your tags use a different convention.

To configure it:

1. Set `UPSTREAM_REPOSITORY` in the workflow to the public GitHub repository that publishes your application's releases, in `owner/repository` format.
2. Replace the placeholder commands in **Build and stage application**. Use the provided `PACKAGE_VERSION` to select the source version, then create the configured `DEB_SOURCE_DIR`.
3. Review the package settings and make sure your project can produce the selected architecture.
4. Save the file as `.github/workflows/release-deb.yml` on the repository's default branch. GitHub only schedules workflows present on the default branch.
5. Enable Actions and allow `contents: write` so the workflow can upload package assets to GitHub Releases.

For example, a project that builds with `make install` might customize the step like this:

```yaml
- name: Build and stage application
  env:
    PACKAGE_VERSION: ${{ needs.resolve-release.outputs.package_version }}
  run: |
    # Fetch or check out your project's source at PACKAGE_VERSION here.
    ./configure --prefix=/usr
    make
    make DESTDIR="$GITHUB_WORKSPACE/payload" install
```

Replace the source-fetching and build commands with those used by your project. The `DESTDIR` example only works if the project's install target supports it.

The workflow uses GitHub's `releases/latest` API for scheduled checks, so the upstream repository must have published GitHub Releases. That API does not select drafts or prereleases. The example is configured for public upstream repositories; access to a private upstream requires adapting authentication. If no upstream release is available, the check fails rather than silently choosing a tag.

The upstream release tag is also used as the release tag in the packaging repository. Make sure that is appropriate for your release strategy and does not conflict with a different release already using the same tag.

## Verify package contents

Inspect a package and verify its checksum:

```bash
dpkg-deb --info dist/my-app_1.2.3-1_amd64.deb
dpkg-deb --contents dist/my-app_1.2.3-1_amd64.deb
(cd dist && sha256sum --check my-app_1.2.3-1_amd64.deb.sha256)
```

Install it on a compatible Debian-based system to test application behavior:

```bash
sudo apt install ./dist/my-app_1.2.3-1_amd64.deb
```

## License

This project is released under the [MIT License](LICENSE). Packages created with the builder retain the licenses of their included software; include the relevant license notices in your payload.
