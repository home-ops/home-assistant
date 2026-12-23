# syntax=docker/dockerfile:1
ARG OIDC_VERSION=v1.4.0
ARG OIDC_COMMIT=fd43c1e11751d97e05fa6d78dbecef78fd3f4ff2

FROM scratch AS oidc
ARG OIDC_COMMIT
ADD https://github.com/christiaangoossens/hass-oidc-auth.git#${OIDC_COMMIT} /

FROM ghcr.io/home-assistant/home-assistant:2026.12.3@sha256:fa89e5dd48140095bf5294949a4c8fdf5fd1bcf25bd2ef5b94638a68a140bbae
ARG OIDC_VERSION
ARG OIDC_COMMIT

LABEL org.opencontainers.image.source="https://github.com/home-ops/home-assistant" \
      org.opencontainers.image.url="https://github.com/home-ops/home-assistant" \
      org.opencontainers.image.title="Home Assistant, non-root, with OpenID Connect sign-in" \
      org.opencontainers.image.description="The official Home Assistant image, running as non-root on a read-only disk, with hass-oidc-auth built in" \
      io.home-ops.home-assistant.oidc-version="${OIDC_VERSION}" \
      io.home-ops.home-assistant.oidc-commit="${OIDC_COMMIT}"

# Security fixes for the system packages, between Home Assistant releases.
RUN apk upgrade --no-cache

COPY --from=oidc /custom_components/auth_oidc /opt/home-ops/auth_oidc
COPY --from=oidc /LICENSE* /opt/home-ops/licenses/hass-oidc-auth/
COPY requirements.txt /opt/home-ops/requirements.txt
COPY --chmod=0755 rootfs/entrypoint.sh /opt/home-ops/entrypoint.sh

# The constraints keep these from changing any package Home Assistant pins.
RUN uv pip install --no-build \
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
