#!/usr/bin/env bash
# Print the latest stable LAME release from SourceForge (upstream).
#
# Skips beta folders (e.g. 4.1beta1). Stock 3.100 failed on GCC 15; 4.0+ is the
# current stable line and builds on Ubuntu 26.04.
#
# Usage:
#   ./scripts/resolve-lame.sh            # 4.0
#   ./scripts/resolve-lame.sh --url      # tarball URL
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck disable=SC1091
. "${ROOT}/versions.env"

mode="${1:-}"
FILES_URL="https://sourceforge.net/projects/lame/files/lame/"

mapfile -t versions < <(
  curl -fsSL "$FILES_URL" \
    | grep -oE 'files/lame/[0-9][^"/]+/' \
    | sed -E 's|^files/lame/||; s|/$||' \
    | grep -E '^[0-9]+(\.[0-9]+)+$' \
    | sort -u \
    | sort -V
)

if [[ ${#versions[@]} -eq 0 ]]; then
  echo "No stable LAME releases found on SourceForge" >&2
  exit 1
fi

latest="${versions[-1]}"
url="https://downloads.sourceforge.net/project/lame/lame/${latest}/lame-${latest}.tar.gz"

case "$mode" in
  --url) echo "$url" ;;
  ""|--version) echo "$latest" ;;
  *)
    echo "Unknown option: $mode (use --version or --url)" >&2
    exit 1
    ;;
esac
