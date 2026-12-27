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

IFS=',' read -r -a RAW_DISTRIBUTIONS <<< "${TARGET_DISTRIBUTIONS:-}"
declare -a DISTROS=()
declare -A DISTRO_IMAGES=()
declare -A SEEN_DISTRIBUTIONS=()

for raw_entry in "${RAW_DISTRIBUTIONS[@]}"; do
    entry="$(printf '%s' "${raw_entry}" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
    if [[ -z "${entry}" ]]; then
        continue
    fi

    image=""
    if [[ "${entry}" == *"="* ]]; then
        distro="$(printf '%s' "${entry%%=*}" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
        image="$(printf '%s' "${entry#*=}" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
        if [[ -z "${distro}" || -z "${image}" ]]; then
            echo "Error: Invalid TARGET_DISTRIBUTIONS entry '${entry}'." >&2
            exit 2
        fi
    elif [[ "${entry}" == *"@"* || "${entry}" == *":"* ]]; then
        if [[ "${entry}" == *"@"* || "${entry##*/}" != *":"* ]]; then
            echo "Error: Specify '${entry}' as a Docker image with a tag (for example, debian:bookworm-slim) or as 'codename=image'." >&2
            exit 2
        fi
        image="${entry}"
        tag="${image##*:}"
        distro="${tag%-slim}"
    else
        # Plain codename (e.g. "bookworm")
        distro="${entry}"
    fi

    if [[ ! "${distro}" =~ ^[a-z0-9][a-z0-9+.-]*$ ]]; then
        echo "Error: Invalid distribution codename '${distro}' derived from '${entry}'." >&2
        exit 2
    fi
    if [[ -n "${SEEN_DISTRIBUTIONS[$distro]:-}" ]]; then
        echo "Error: Target distribution '${distro}' is listed more than once." >&2
        exit 2
    fi
    SEEN_DISTRIBUTIONS["$distro"]=1
    DISTROS+=("${distro}")
    DISTRO_IMAGES["$distro"]="${image}"
done

if [[ ${#DISTROS[@]} -eq 0 ]]; then
    echo "Error: TARGET_DISTRIBUTIONS must contain at least one distribution." >&2
    exit 2
fi

# Load optional labels recorded from /etc/os-release during builds (dist/distro-*.info)
INFO_DIR="${DISTRO_INFO_DIR:-${REPO_ROOT}/dist}"
declare -A DISTRO_LABELS=()
if [[ -d "${INFO_DIR}" ]]; then
    shopt -s nullglob
    for info_file in "${INFO_DIR}"/distro-*.info; do
        if IFS=$'\t' read -r info_distro info_label < "${info_file}"; then
            if [[ -n "${info_distro}" && -n "${info_label}" && -z "${DISTRO_LABELS[$info_distro]:-}" ]]; then
                DISTRO_LABELS["$info_distro"]="${info_label}"
            fi
        fi
    done
    shopt -u nullglob
fi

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
    for distro in "${DISTROS[@]}"; do
        if [[ -n "${DISTRO_LABELS[$distro]:-}" ]]; then
            label="${DISTRO_LABELS[$distro]}"
        elif [[ -n "${DISTRO_IMAGES[$distro]:-}" ]]; then
            image_ref="${DISTRO_IMAGES[$distro]%@*}"
            image_name="${image_ref##*/}"
            image_family="${image_name%%:*}"
            if [[ -n "${image_family}" ]]; then
                label="${image_family^} (${distro})"
            else
                label="${distro}"
            fi
        else
            label="${distro}"
        fi
        printf -- '- **%s** (`~%s`)\n' "${label}" "${distro}"
    done

    printf '\n### Installation\n'
    printf 'Choose the package matching your distribution and architecture:\n\n'
    printf '```bash\nsudo dpkg -i %s_%s-%s~<distro>_<arch>.deb\n```\n' \
        "${PACKAGE_NAME}" "${VERSION}" "${REVISION}"
}
