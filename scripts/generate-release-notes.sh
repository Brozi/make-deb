#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

if [[ -f "${REPO_ROOT}/package.env" ]]; then
    # shellcheck source=../package.env
    source "${REPO_ROOT}/package.env"
fi

if [[ $# -lt 2 || $# -gt 3 ]]; then
    echo "Usage: $(basename "$0") <version> <arch|all> [revision]" >&2
    exit 2
fi

VERSION="$1"
TARGET_ARCH="$2"
REVISION="${3:-${PACKAGE_REVISION:-1}}"

case "${TARGET_ARCH}" in
    all) ARCHITECTURES=(amd64 arm64) ;;
    amd64|arm64) ARCHITECTURES=("${TARGET_ARCH}") ;;
    *)
        echo "Error: Unsupported architecture '${TARGET_ARCH}'. Use all, amd64, or arm64." >&2
        exit 2
        ;;
esac

read -r -a DISTRIBUTIONS <<< "${TARGET_DISTRIBUTIONS//,/ }"
if [[ ${#DISTRIBUTIONS[@]} -eq 0 ]]; then
    echo "Error: TARGET_DISTRIBUTIONS must contain at least one supported codename." >&2
    exit 2
fi
declare -A SEEN_DISTRIBUTIONS=()

{
    printf '## %s %s Debian packages\n\n' "${PACKAGE_NAME}" "${VERSION}"
    printf '%s\n\n' "${DESCRIPTION_SUMMARY}"
    if [[ -n "${DESCRIPTION_BODY:-}" ]]; then
        printf '%s\n' "${DESCRIPTION_BODY}" |
            sed 's/^[[:space:]]*//; s/^\.$//'
        printf '\n\n'
    fi

    printf '### Package details\n'
    printf -- '- **Package:** `%s`\n' "${PACKAGE_NAME}"
    printf -- '- **Version:** `%s-%s~<distro>`\n' "${VERSION}" "${REVISION}"
    printf -- '- **Maintainer:** %s\n' "${MAINTAINER}"
    printf -- '- **Section:** %s\n' "${SECTION}"
    printf -- '- **Priority:** %s\n' "${PRIORITY}"
    if [[ -n "${HOMEPAGE}" ]]; then
        printf -- '- **Homepage:** %s\n' "${HOMEPAGE}"
    fi
    if [[ -n "${DEPENDS:-}" ]]; then
        printf -- '- **Depends:** %s\n' "${DEPENDS}"
    fi
    if [[ -n "${RECOMMENDS:-}" ]]; then
        printf -- '- **Recommends:** %s\n' "${RECOMMENDS}"
    fi
    printf -- '- **Architectures:** %s\n' "${ARCHITECTURES[*]}"

    printf '\n### Distribution variants\n'
    for distro in "${DISTRIBUTIONS[@]}"; do
        if [[ -n "${SEEN_DISTRIBUTIONS[$distro]:-}" ]]; then
            echo "Error: Target distribution '${distro}' is listed more than once." >&2
            exit 2
        fi
        SEEN_DISTRIBUTIONS["$distro"]=1
        case "${distro}" in
            bookworm) label="Debian 12 (Bookworm)" ;;
            trixie) label="Debian 13 (Trixie)" ;;
            noble) label="Ubuntu 24.04 LTS (Noble)" ;;
            resolute) label="Ubuntu 26.04 LTS (Resolute)" ;;
            *)
                echo "Error: Unsupported target distribution '${distro}'." >&2
                exit 2
                ;;
        esac
        printf -- '- **%s** (`~%s`)\n' "${label}" "${distro}"
    done

    printf '\n### Installation\n'
    printf 'Choose the package matching your distribution and architecture:\n\n'
    printf '```bash\nsudo dpkg -i %s_%s-%s~<distro>_<arch>.deb\n```\n' \
        "${PACKAGE_NAME}" "${VERSION}" "${REVISION}"
}
