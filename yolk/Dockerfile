# ----------------------------------
# Pelican Panel yolk: KYBER dedicated server
# STAR WARS Battlefront II (2017) via KYBER, on GE-Proton's Wine by default
# ----------------------------------
#
# A thin layer on KYBER's official server image, the only public source of the
# Linux kyber_cli, the Maxima helpers and the KYBER module. This layer adapts it
# to Pelican (a "container" user, HOME=/home/container, tini, a STARTUP-driven
# entrypoint) and bakes one GE-Proton build. Other Wine runtimes are fetched at
# boot by the launcher (see WINE_RUNTIME / WINE_VERSION in the egg).
#
# Base: ghcr.io/armchairdevelopers/kyber-server:latest is the head of KYBER's
# stable branch. registry.kyber.gg/kyber-server:latest is an older 1.0 build
# (checked 2026-12-03), so it is not the default.
# Needs 2.0.0-beta10.3 or newer (patch_game, for EA's December 2026 game update).

ARG KYBER_IMAGE=ghcr.io/armchairdevelopers/kyber-server:latest
FROM --platform=linux/amd64 ${KYBER_IMAGE} AS base

# Digest of that base (set by tools/build-yolk.sh): lets the daily workflow and the launcher see
# when KYBER has released something newer.
ARG KYBER_BASE_DIGEST=unknown
# sha256 of the upstream entrypoint this launcher was written against. When upstream changes how a
# server is started (as in 2.0.0-beta10.3, which needs a patched game exe), the build stops here
# instead of publishing an image that can't start: compare /opt/kyber/entrypoint.sh with
# yolk/kyber-server, then update this value.
ARG KYBER_ENTRYPOINT_SHA256=c4f7cc7246f99459bf55e2531a8d6ecd4cf2ce6b38ddf37b36a5b278b41a0b2b
ARG PROTON_GE_VERSION=GE-Proton11-16
ARG PROTON_GE_ASSET=GE-Proton11-16-x86_64.tar.gz
ARG PROTON_GE_SHA512=ea6d7c8b0f9f1bda56d89887674491cdf23f197b23be6c559e932469c47216dd321ca2bc7d12d4f63bc985e2e9b390464749bbb421b7d30026fa4b8fda264822

LABEL org.opencontainers.image.title="kyber-yolk" \
      org.opencontainers.image.description="Pelican yolk for KYBER (Star Wars Battlefront II) dedicated servers" \
      org.opencontainers.image.authors="Stealthx3" \
      org.opencontainers.image.licenses=MIT \
      org.opencontainers.image.source="https://github.com/Stealthx3/kyber-egg" \
      org.opencontainers.image.base.name="ghcr.io/armchairdevelopers/kyber-server:latest" \
      org.opencontainers.image.base.digest="${KYBER_BASE_DIGEST}"

USER root
ENV DEBIAN_FRONTEND=noninteractive

# tini: PID 1 and signal forwarding. iproute2: INTERNAL_IP. socat: port relay.
# curl, git, xz-utils: resolve and fetch Wine runtimes at boot.
# libpcap, libcapi20, GStreamer GL, PipeWire: optional libraries some Wine/Proton
# DLLs link against (ldd in stage 1); harmless for a headless server.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      tini iproute2 tzdata ca-certificates curl git xz-utils socat \
      libpcap0.8t64 libcapi20-3t64 libgstreamer-gl1.0-0 libpipewire-0.3-0t64 \
 && rm -rf /var/lib/apt/lists/*

# Bundled GE-Proton, checked against its published sha512.
RUN set -eu; \
    dir="/opt/runtimes/proton-ge/${PROTON_GE_VERSION}"; \
    curl -fsSL -o /tmp/proton.tar.gz \
      "https://github.com/GloriousEggroll/proton-ge-custom/releases/download/${PROTON_GE_VERSION}/${PROTON_GE_ASSET}"; \
    echo "${PROTON_GE_SHA512}  /tmp/proton.tar.gz" | sha512sum -c -; \
    mkdir -p "$dir"; \
    tar -xzf /tmp/proton.tar.gz -C "$dir" --strip-components=1; \
    rm -f /tmp/proton.tar.gz; \
    test -x "$dir/files/bin/wine64" || test -x "$dir/files/bin/wine"

RUN set -eu; \
    echo "${KYBER_ENTRYPOINT_SHA256}  /opt/kyber/entrypoint.sh" | sha256sum -c - || \
      { echo "KYBER changed how its server is started; review /opt/kyber/entrypoint.sh:" >&2; cat /opt/kyber/entrypoint.sh >&2; exit 1; }; \
    /opt/kyber/kyber_cli patch_game --help | grep -q -- --game-path; \
    grep -aqE '/shift/star_wars_battlefront/[A-Za-z0-9_/]+\.zip' /opt/kyber/librust_lib.so

# The module lives under /root, which Wings' unprivileged uid can't read: copy it
# out. Fail the build loudly if any path the launcher relies on has moved.
RUN set -eu; \
    for f in /opt/kyber/kyber_cli /opt/kyber/librust_lib.so /opt/kyber/maxima-bootstrap /opt/kyber/wine-helper.exe \
             /root/.local/share/kyber/module/Kyber.dll /root/.local/share/kyber/module/vivoxsdk.dll \
             /home/kyber/wine/bin/wine64 /opt/wine-devel/bin/wine; do \
      test -e "$f" || { echo "expected upstream file missing: $f" >&2; exit 1; }; \
    done; \
    mkdir -p /opt/kyber/module; \
    cp -a /root/.local/share/kyber/module/. /opt/kyber/module/; \
    chmod -R a+rX /opt/kyber /home/kyber /opt/runtimes

# Pelican expects a user named "container" with HOME=/home/container.
RUN useradd -m -d /home/container -s /bin/bash container

ENV USER=container \
    HOME=/home/container \
    FRB_DART_LOAD_EXTERNAL_LIBRARY_NATIVE_LIB_DIR=/opt/kyber/ \
    LD_LIBRARY_PATH=/opt/kyber \
    KYBER_BYPASS_DOCKER_I_REALLY_KNOW_WHAT_I_AM_DOING=1 \
    MAXIMA_DISABLE_WINE_VERIFICATION=1 \
    MAXIMA_DISABLE_QRC=1 \
    KYBER_BASE_DIGEST=${KYBER_BASE_DIGEST} \
    KYBER_WINE_BUNDLED=/opt/wine-devel/bin/wine \
    KYBER_WINE_GE_BUNDLED=/home/kyber/wine/bin/wine64 \
    KYBER_WINE_GE_BUNDLED_VERSION=GE-Proton8-26 \
    KYBER_PROTON_GE_BUNDLED=/opt/runtimes/proton-ge/${PROTON_GE_VERSION} \
    KYBER_PROTON_GE_BUNDLED_VERSION=${PROTON_GE_VERSION}

COPY --chmod=0755 kyber-server /usr/local/bin/kyber-server
COPY --chmod=0755 entrypoint.sh /entrypoint.sh
# Optional diagnostic plugin (KYBER_TICK_STATS=1): logs the server's tick statistics.
COPY --chmod=0755 plugins/ /opt/kyber/plugins/

# KYBER's game port is fixed at 25200/udp inside the container; the launcher
# relays the panel's SERVER_PORT to it. Players normally arrive via KYBER's proxies.
EXPOSE 25200/udp
STOPSIGNAL SIGINT
ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["/entrypoint.sh"]

# Install container (tag :installer). Wings runs the egg's install script with the
# image's own user and mounts /mnt/install and /mnt/server root-owned, so the
# installer must be root. It shares every layer with the runtime image.
FROM base AS installer
USER root
WORKDIR /mnt/server

# Runtime container (default target, tag :latest). Wings always starts server
# containers with its own user (system.user in config.yml, uid 988 by default),
# so the image's default user only matters for install containers, which Wings
# starts with no user. Leaving it root means an egg whose install container is
# still :latest installs too.
FROM base AS yolk
USER root
WORKDIR /home/container
