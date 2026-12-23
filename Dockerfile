# syntax=docker/dockerfile:1@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183
# renovate: datasource=github-tags depName=ikatson/rqbit
ARG APP_VERSION=v9.1.0
ARG APP_COMMIT=4309d38769ef93f6ee4f01a1ab147009a197fa8f

# Source and web UI dependencies. The web UI is bundled by upstream's build.rs in the next stage, from the packages
# installed here out of upstream's committed package-lock.json.
FROM dhi.io/node:24-dev@sha256:86653876ce08bb6f8eddffe49e7aff005d9802c04b2f2b0474abf3ee7d1e97c8 AS web
ARG APP_VERSION
ARG APP_COMMIT
WORKDIR /src
# Upstream does not sign its tags: source integrity is the pinned commit.
RUN git clone --depth 1 --branch "${APP_VERSION}" https://github.com/ikatson/rqbit.git . \
 && test "$(git rev-parse HEAD)" = "${APP_COMMIT}" \
 && npm ci --ignore-scripts --no-audit --no-fund

FROM dhi.io/rust:1-dev@sha256:1d1728d1417385c82876937e7b517834761a97bf1a1503ce6a6b77a5c6746243 AS build
# upstream's crates/librqbit/build.rs runs `npm install` and `npm run build`, so this stage needs node and npm.
COPY --from=web /usr/bin/node /usr/bin/node
COPY --from=web /usr/lib/nodejs /usr/lib/nodejs
COPY --from=web /src /src
RUN ln -s /usr/lib/nodejs/npm/bin/npm-cli.js /usr/local/bin/npm && node --version && npm --version
ENV CARGO_HOME=/cargo
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
# Records the linked crates in the binary (section .dep-v0), so that Trivy, Grype and the SBOM can see them.
# renovate: component datasource=crate depName=cargo-auditable
ARG CARGO_AUDITABLE_VERSION=0.7.8
RUN cargo install --locked cargo-auditable --version "${CARGO_AUDITABLE_VERSION}"
COPY scripts/ /scripts/
COPY lock/ /lock/
WORKDIR /src
# The build uses upstream's Cargo.lock with the changes listed in lock/changes.txt, and fails if upstream's lockfile is not
# the one the overlay was generated from, or if the overlay differs from it in any other way (KD-001).
RUN --network=none node /scripts/check-lock.js Cargo.lock /lock && cp /lock/Cargo.lock Cargo.lock
RUN cargo fetch --locked --target "$(rustc -vV | sed -n 's/^host: //p')"
COPY notices/ /notices/
# No network from here on: cargo and npm can only use what the two dependency steps above installed from the lockfiles.
# npm is forced offline, and both the lockfile and the installed tree must be unchanged after build.rs ran `npm install`.
RUN --network=none sha256sum package-lock.json node_modules/.package-lock.json > /tmp/npm.sha256 \
 && npm_config_offline=true npm_config_ignore_scripts=true npm_config_audit=false npm_config_fund=false \
    cargo auditable build --locked --offline --release -p rqbit --no-default-features --features webui,rust-tls \
 && sha256sum -c /tmp/npm.sha256 \
 && cmp Cargo.lock /lock/Cargo.lock \
 && node /scripts/check-auditable.js target/release/rqbit /lock \
 && install -D -m 0555 target/release/rqbit /out/rootfs/usr/bin/rqbit
RUN --network=none /scripts/notices.sh /out/doc
RUN --network=none mkdir -p /out/vol/config /out/vol/downloads

FROM dhi.io/static:20250419-glibc-debian13@sha256:6cea3220809ef67a9b421b7ccd71a57b822364c8430efa4bf0ed037f7d7b5db2
ARG APP_VERSION
ARG APP_COMMIT
LABEL org.opencontainers.image.source="https://github.com/D10Scot/rqbit-hardened" \
      org.opencontainers.image.title="rqbit" \
      org.opencontainers.image.licenses="Apache-2.0" \
      org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.revision="${APP_COMMIT}"
COPY --from=build /out/rootfs/ /
COPY --from=build --chown=99:100 /out/vol/ /
COPY --from=build /out/doc/ /usr/share/doc/
USER 99:100
# The API listen address is deliberately not set: upstream's loopback default applies. The API has no login, so the operator
# opens it (RQBIT_HTTP_API_LISTEN_ADDR) only on a private Docker network. See README.
# UPnP port forwarding (asks the router to open the torrent port) is off by default here; upstream has it on.
ENV HOME=/config \
    XDG_CACHE_HOME=/config/cache \
    XDG_DATA_HOME=/config/data \
    TZ=UTC \
    RQBIT_LISTEN_PORT=4240 \
    RQBIT_SESSION_PERSISTENCE_LOCATION=/config/session \
    RQBIT_UPNP_PORT_FORWARD_DISABLE=true
EXPOSE 3030 4240
ENTRYPOINT ["/usr/bin/rqbit"]
CMD ["server", "start", "/downloads"]
