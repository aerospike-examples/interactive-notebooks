#!/bin/bash
# Update Dockerfile with Aerospike Server Enterprise version, bundled Tools version and tarball SHA256.
#
# Usage: ./update.sh [server-version]        e.g. ./update.sh 8.2.1.0
#        DISTRO=ubuntu22.04 ./update.sh ...  (default ubuntu24.04; must match the Dockerfile base image)
#
# Changes from the previous update.sh:
#   * ubuntu20.04 -> ${DISTRO} (default ubuntu24.04); 8.2 has no Ubuntu 20.04 packages, so the old script
#     silently produced an empty tools version and an empty SHA256.
#   * Fails loudly if the version, tools version or SHA256 can't be found (curl -f, explicit checks).
#   * "sed -ir" -> "sed -i": with GNU sed, -ir means "in-place with backup suffix r", which left a stray
#     "Dockerfiler" file behind and did NOT enable extended regex.
#   * Also updates ARG AEROSPIKE_DISTRO in the Dockerfile.
#   * Prints the bundled Tools version so you can decide whether AEROSPIKE_TOOLS_STANDALONE is needed.
set -euo pipefail

BASE="https://download.aerospike.com/artifacts/aerospike-server-enterprise"
DISTRO="${DISTRO:-ubuntu24.04}"
ARCH="x86_64"

if [ -z "${1:-}" ]; then
   serverVer="$(curl -fsSL "$BASE/" | grep -E '<a href="[0-9.-]+[-]*.*/"' | sed -r 's!.*<a href="([0-9.-]+[-]*.*)/".*!\1!' | sort -V | tail -1)"
else
   serverVer=$1
fi
[ -n "$serverVer" ] || { echo "ERROR: could not determine server version" >&2; exit 1; }

listing="$(curl -fsSL "$BASE/$serverVer/")"
tarball="$(printf '%s\n' "$listing" | grep -o "aerospike-server-enterprise_${serverVer}_tools-[^\"<>]*_${DISTRO}_${ARCH}\.tgz" | sort -u | tail -1 || true)"
if [ -z "$tarball" ]; then
   echo "ERROR: no ${DISTRO} ${ARCH} tarball found for $serverVer. Available tarballs:" >&2
   printf '%s\n' "$listing" | grep -o 'aerospike-server-enterprise_[^"<>]*\.tgz' | sort -u >&2 || true
   exit 1
fi
toolsVer="$(printf '%s\n' "$tarball" | sed "s/^aerospike-server-enterprise_${serverVer}_tools-\(.*\)_${DISTRO}_${ARCH}\.tgz$/\1/")"

sha256="$(curl -fsSL "$BASE/$serverVer/$tarball.sha256" | cut -d' ' -f1)"
[[ "$sha256" =~ ^[0-9a-f]{64}$ ]] || { echo "ERROR: bad SHA256 '$sha256' for $tarball" >&2; exit 1; }

echo "Server: $serverVer  Bundled tools: $toolsVer  Distro: $DISTRO"
echo "Tarball: $tarball"
echo "SHA256:  $sha256"

set -x
sed -i 's/^\(ENV AEROSPIKE_VERSION\) .*/\1 '"$serverVer"'/; s/^\(ENV AEROSPIKE_SHA256\) .*/\1 '"$sha256"'/; s/^\(ARG AEROSPIKE_TOOLS_VERSION\).*/\1='"$toolsVer"'/; s/^\(ARG AEROSPIKE_DISTRO\).*/\1='"$DISTRO"'/' Dockerfile
set +x
grep -E '^(ENV AEROSPIKE_VERSION|ENV AEROSPIKE_SHA256|ARG AEROSPIKE_TOOLS_VERSION|ARG AEROSPIKE_DISTRO|ARG AEROSPIKE_TOOLS_STANDALONE)' Dockerfile
