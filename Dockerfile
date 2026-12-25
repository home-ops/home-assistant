# syntax=docker/dockerfile:1@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183
ARG OIDC_VERSION=v1.4.0
ARG OIDC_SHA256=b0d27b8128ccc9bdca9f0962fd5fa44c5c790c34fa6c01851b73a8ac4b43a0fb

FROM ghcr.io/home-assistant/home-assistant:2026.12.3@sha256:fa89e5dd48140095bf5294949a4c8fdf5fd1bcf25bd2ef5b94638a68a140bbae
ARG OIDC_VERSION
ARG OIDC_SHA256

LABEL org.opencontainers.image.source="https://github.com/home-ops/home-assistant" \
      org.opencontainers.image.url="https://github.com/home-ops/home-assistant" \
      org.opencontainers.image.title="Home Assistant, non-root, with OpenID Connect sign-in" \
      org.opencontainers.image.description="The official Home Assistant image, running as non-root on a read-only disk, with hass-oidc-auth built in" \
      io.home-ops.home-assistant.oidc-version="${OIDC_VERSION}"

# Security fixes for the system packages, between Home Assistant releases.
RUN apk upgrade --no-cache

# The release, not the source: only the release has the stylesheet of the sign-in pages.
ADD --checksum=sha256:${OIDC_SHA256} \
  https://github.com/christiaangoossens/hass-oidc-auth/releases/download/${OIDC_VERSION}/hass-oidc-auth.zip \
  /tmp/hass-oidc-auth.zip
COPY licenses /opt/home-ops/licenses
COPY requirements.txt /opt/home-ops/requirements.txt
COPY --chmod=0755 rootfs/entrypoint.sh /opt/home-ops/entrypoint.sh

# The constraints keep these from changing any package Home Assistant pins.
RUN mkdir /opt/home-ops/auth_oidc \
    && python3 -m zipfile -e /tmp/hass-oidc-auth.zip /opt/home-ops/auth_oidc \
    && rm /tmp/hass-oidc-auth.zip \
    && uv pip install --no-build \
      --constraint /usr/src/homeassistant/homeassistant/package_constraints.txt \
      --requirement /opt/home-ops/requirements.txt \
    && test "v$(jq -r .version /opt/home-ops/auth_oidc/manifest.json)" = "${OIDC_VERSION}" \
    && python3 -m compileall -q /opt/home-ops/auth_oidc \
    && date -u +%Y%m%dT%H%M%SZ > /opt/home-ops/build

# HOME: user 1000 has no home directory, and the image's disk is read-only.
# PYTHONUSERBASE: packages that other custom integrations ask for go to the /config volume.
ENV HOME=/tmp \
    PYTHONUSERBASE=/config/deps

USER 1000:1000
WORKDIR /config
EXPOSE 8123
ENTRYPOINT ["/opt/home-ops/entrypoint.sh"]
