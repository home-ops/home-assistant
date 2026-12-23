#!/bin/sh
# Starts Home Assistant without the official image's init system, which needs root.
set -eu

# The sign-in integration comes from the image, so it always matches the version that was tested.
link=/config/custom_components/auth_oidc
if [ -e "$link" ] && [ ! -L "$link" ]; then
  echo "$link is a separate copy of the sign-in integration. Remove it: this image has its own." >&2
  exit 1
fi
mkdir -p /config/custom_components
ln -sfn /opt/home-ops/auth_oidc "$link"

# Packages added for one image can hide newer ones in the next, so start over when the image changes.
if [ "$(cat "$PYTHONUSERBASE/.build" 2>/dev/null)" != "$(cat /opt/home-ops/build)" ]; then
  rm -rf "$PYTHONUSERBASE"
fi
# Python looks in this folder only if it exists when Python starts.
mkdir -p "$(python3 -c 'import site; print(site.getusersitepackages())')"
cp /opt/home-ops/build "$PYTHONUSERBASE/.build"

# With this set, Home Assistant would install packages into the image's read-only disk.
unset UV_SYSTEM_PYTHON
export PYTHONMALLOC="${PYTHONMALLOC:-mimalloc}"
exec python3 -P -m homeassistant --config /config "$@"
