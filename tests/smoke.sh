#!/usr/bin/env bash
# Runs the image as the cluster does (non-root, read-only disk, no capabilities) next to a real Dex.
set -euo pipefail

image=$1
dex=ghcr.io/dexidp/dex:v2.46.0@sha256:933fcd3f523338c847b88ef84a7145fb2fcb7b9917f08418612afeaaa2001777
here=$(cd "$(dirname "$0")" && pwd)
volume=ha-smoke-$$

finish() {
  status=$?
  if [ "$status" -ne 0 ]; then
    docker logs ha-smoke 2>&1 | tail -80 || true
    docker logs dex-smoke 2>&1 | tail -20 || true
  fi
  docker rm -f ha-smoke dex-smoke >/dev/null 2>&1 || true
  docker volume rm "$volume" >/dev/null 2>&1 || true
}
trap finish EXIT

test "$(docker run --rm --entrypoint id "$image" -u):$(docker run --rm --entrypoint id "$image" -g)" = 1000:1000

docker volume create "$volume" >/dev/null
docker run --rm --user 0 --entrypoint sh -v "$volume:/config" -v "$here:/tests:ro" "$image" \
  -c 'cp /tests/configuration.yaml /config/ && chown -R 1000:1000 /config'

docker run -d --name dex-smoke --network host -v "$here/dex.yaml:/dex.yaml:ro" "$dex" \
  dex serve /dex.yaml >/dev/null
docker run -d --name ha-smoke --network host --memory 2g \
  --read-only --user 1000:1000 --cap-drop ALL --security-opt no-new-privileges \
  --tmpfs /tmp:rw,mode=1777,size=512m -v "$volume:/config" "$image" >/dev/null

python3 "$here/sign_in.py" --first-start

# A restart must find everything in place and keep the accounts.
docker restart ha-smoke >/dev/null
python3 "$here/sign_in.py"

if docker logs ha-smoke 2>&1 | grep -F 'Read-only file system'; then
  echo "FAILED: something tried to write to the image's disk" >&2
  exit 1
fi

if docker logs ha-smoke 2>&1 | grep -F 'reinstall the integration'; then
  echo "FAILED: the sign-in integration is incomplete" >&2
  exit 1
fi

# Packages for other custom integrations must land on the volume, and Home Assistant must find them.
docker exec ha-smoke env -u UV_SYSTEM_PYTHON python3 -c '
from homeassistant.util.package import install_package
import importlib
assert install_package("cowsay==6.1")
importlib.invalidate_caches()
import cowsay
assert cowsay.__file__.startswith("/config/deps/"), cowsay.__file__
print("ok: extra packages install to", cowsay.__file__)'

# The nightly backup runs this image's tar with these options.
files=$(docker exec ha-smoke tar -czf - -C /config \
  --exclude='./home-assistant_v2.db*' --exclude='./deps' --exclude='./custom_components/auth_oidc' . | tar -tzf -)
grep -qx './configuration.yaml' <<<"$files"
grep -qx './.storage/auth' <<<"$files"
if grep -E '^\./(home-assistant_v2\.db|deps/|custom_components/auth_oidc)' <<<"$files"; then
  echo "FAILED: the archive holds files it should leave out" >&2
  exit 1
fi
echo "ok: the backup's archive holds the settings and leaves out the rest"
docker exec ha-smoke jq --version
echo "--- warnings and errors Home Assistant logged"
docker logs ha-smoke 2>&1 | grep -E 'WARNING|ERROR' | sort | uniq -c | sort -rn | head -40 || true
