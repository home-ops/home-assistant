#!/usr/bin/env bash
# Compares two local images by settings, source files (their hash is a label),
# and system and Python packages. Image digests can't tell, because every
# build writes new file times.
#
# Usage: same-image.sh <published image> <new image>
# Exit code: 0 the same, 1 different (and prints how), 2 could not compare.
set -uo pipefail

run() {
  local image="$1"
  shift
  docker run --rm --network none --entrypoint "$1" "$image" "${@:2}"
}

# Chained with &&, so a failure in any step counts.
describe() {
  echo '# Settings and source' &&
    docker image inspect --format '{{json .Config}}' "$1" | jq -eS . &&
    echo '# System packages' &&
    run "$1" apk info -v | sort &&
    echo '# Python packages' &&
    run "$1" uv pip freeze --no-cache | sort
}

work="$(mktemp -d)" || exit 2
trap 'rm -rf "$work"' EXIT
describe "$1" > "$work/published" || exit 2
describe "$2" > "$work/new" || exit 2
diff -U0 "$work/published" "$work/new"
