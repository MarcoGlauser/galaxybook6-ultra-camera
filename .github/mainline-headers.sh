#!/bin/bash
# Download the headers of the newest mainline kernel Ubuntu has built, release
# candidates included, into a directory. Used by CI. Prints the kernel's tag.
#
#   mainline-headers.sh <directory>
set -euo pipefail

site=https://kernel.ubuntu.com/mainline
get() { curl -fsSL --connect-timeout 20 --retry 3 --retry-delay 5 --retry-all-errors "$@"; }

# "~" makes a release candidate sort before its release.
mapfile -t tags < <(get "$site/" | grep -oE 'href="v[0-9]+\.[0-9.]+(-rc[0-9]+)?/' |
    sed -e 's/^href="//' -e 's|/$||' -e 's/-rc/~rc/' | sort -Vru | sed 's/~rc/-rc/')

# Some builds fail and have no packages; take the newest that has them.
for tag in "${tags[@]:0:10}"; do
    mapfile -t debs < <(get "$site/$tag/amd64/" |
        grep -oE 'href="linux-headers-[^"]*_(all|amd64)\.deb"' | cut -d'"' -f2 |
        grep -v lowlatency | sort -u)
    [[ ${#debs[@]} -eq 2 ]] || continue
    mkdir -p "$1"
    for deb in "${debs[@]}"; do get -o "$1/$deb" "$site/$tag/amd64/$deb"; done
    get "$site/$tag/amd64/CHECKSUMS" -o "$1/CHECKSUMS"
    (cd "$1" && grep -E '^[0-9a-f]{64} ' CHECKSUMS | sha256sum --ignore-missing --quiet -c - >&2)
    echo "$tag"
    exit 0
done
echo "No mainline build with headers among: ${tags[*]:0:10}" >&2
exit 1
