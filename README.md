# Home Assistant, non-root, with OpenID Connect sign-in

This repository publishes `ghcr.io/home-ops/home-assistant`: the official
[Home Assistant](https://www.home-assistant.io/) image with three changes.

- **It runs as a normal user on a read-only disk.** The official image starts as
  root and installs packages into itself, which strict Kubernetes policies
  don't allow.
- **OpenID Connect sign-in is built in.** It includes
  [hass-oidc-auth](https://github.com/christiaangoossens/hass-oidc-auth), so a
  pod doesn't download code when it starts.

- **System packages are kept up to date.** Alpine security fixes arrive between
  Home Assistant releases, without waiting for the next one.

Home Assistant itself is unchanged. This is not an official Home Assistant
image.

## Use

Images are for `linux/amd64`. Tags look like
`2026.12.3-oidc1.4.0-<build time>-<commit>` and are never reused. `latest` moves
to the newest build. For a deployment, pin the full tag and its digest, which
each [release](https://github.com/home-ops/home-assistant/releases) lists.

The container needs:

- User and group `1000`, the default. The `/config` volume must be writable by
  that user (`fsGroup: 1000` in Kubernetes).
- A writable `/tmp`, for example an `emptyDir`.
- Port `8123`.

Turn sign-in on in `configuration.yaml` with an `auth_oidc:` section.
[`tests/configuration.yaml`](tests/configuration.yaml) is a working example that
lets in only people who already have a Home Assistant user.

## What happens at start

`rootfs/entrypoint.sh`:

1. Links `/config/custom_components/auth_oidc` to the copy in the image. It
   stops with a message if a separate copy is already there.
2. Prepares `/config/deps`, where Home Assistant puts packages that other custom
   integrations ask for. The folder is emptied when the image changes.
3. Starts Home Assistant.

Devices that need extra privileges, such as Bluetooth adapters or network
discovery over raw sockets, don't work without them. That is the price of
running without root.

## Tests

`tests/smoke.sh` runs the image the way a strict cluster does, next to a real
[Dex](https://dexidp.io/). It checks that:

- the owner account can be created with an email as its username
- the owner can sign in through Dex, also after a restart
- someone without a Home Assistant user is refused
- nothing tries to write to the image's disk
- extra packages install to the volume

Pull requests run it, and nothing is published unless it passes.

## Updates and publishing

Renovate proposes new versions of Home Assistant, hass-oidc-auth and the rest.
Merging to `main` builds, tests, publishes and signs an image.

The same build runs every day at 09:20 UTC to pick up system package updates. It
publishes only if the packages, settings or source files differ from `latest`.

Every published image is scanned with [Trivy](https://trivy.dev/), and so is the
official image it is based on. [`reports/trivy.md`](reports/trivy.md) compares
the two, and the workflow run keeps the full findings for 30 days. Findings
never stop a build. The counts depend on the day's vulnerability database and
don't guarantee that an image is secure.

To check a signature:

```sh
workflow='home-ops/home-assistant/.github/workflows/build.yaml'

cosign verify \
  --certificate-identity="https://github.com/${workflow}@refs/heads/main" \
  --certificate-oidc-issuer='https://token.actions.githubusercontent.com' \
  "ghcr.io/home-ops/home-assistant@sha256:<digest>"
```

## Licenses

The files in this repository are under the MIT license. Home Assistant is under
the Apache License 2.0. hass-oidc-auth keeps its own license, which is in the
image under `/opt/home-ops/licenses/`.
