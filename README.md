# rqbit-hardened

- **Mode:** S (source build)
- **SLSA claim:** Designed for L3, not observed: no image has been published and verified yet.
- **Image:** `ghcr.io/d10scot/rqbit`

Hardened, source-built packaging of [rqbit](https://github.com/ikatson/rqbit), a BitTorrent client written in Rust, built by the
central pipeline in [D10Scot/hardened-images](https://github.com/D10Scot/hardened-images). rqbit is built from a pinned upstream
commit with its committed `package-lock.json` and an overlay of its `Cargo.lock` that raises one vulnerable crate, `url`, to
2.5.9 (see KD-001 in [docs/known-defects.md](docs/known-defects.md)). It runs as `99:100` on a read-only root filesystem with all
capabilities dropped, on a DHI static glibc base with no shell and no package manager.

**No VPN is included.** Peers, trackers and the DHT see the host's public IP address.

## The API has no authentication: keep it private

By default the image keeps upstream's address, `127.0.0.1:3030` **inside the container**, so nothing outside can reach the API
or web UI. For Sonarr and Radarr you open it with `RQBIT_HTTP_API_LISTEN_ADDR=0.0.0.0:3030`, as in the example below. Their
rqbit client sends no credentials, so **the API then has no login**, and it must stay on a private Docker network with **no
published port**. It is opt-in so that nobody gets an open, unauthenticated API without choosing it.

Anyone who can reach port 3030 controls the client. Such a caller can:

- add any torrent, from a file, a magnet link or an `http(s)` URL that **rqbit fetches from inside your network**;
- write it to any folder the container can write, not only `/downloads`: `output_folder` takes any absolute path, and
  `sub_folder` is not checked for `..`. That includes `/config`, where rqbit keeps its session state; with `overwrite=true`,
  which Sonarr itself sends, existing files may be written over;
- delete torrents together with their downloaded files, pause them, change which files and peers they use and the rate limits,
  read the logs and change the log level.

**Publishing on `127.0.0.1` is not protection either.** A web page open in a browser on that host can reach the port:

- the server accepts a cross-origin `POST` (checked with `curl`: a torrent was added with `Origin: https://evil.example` and
  `output_folder=/config/...`). Cross-origin rules only stop the page from reading the answer, and from sending the few
  requests that need a JSON content type;
- it accepts any `Host` header (checked), so a page using DNS rebinding is treated as same-origin and can do everything,
  including reading the replies.

Browsers have their own restrictions on pages calling local addresses; these were not tested and should not be relied on. So
publish no API port. If you want the web UI, put an authenticating reverse proxy that also checks `Origin` and `Host` on the
private network, and publish the proxy instead. Put only containers you trust on that network.

Without Sonarr and Radarr, set `RQBIT_HTTP_BASIC_AUTH_USERPASS=user:password` (rqbit's basic auth, not tested here). It does
not replace the `Origin` check: a browser that has logged in sends the password with cross-origin requests too.

Creating torrents through the API is off (upstream default).

## Run

Verify the image first with [docs/VERIFY.md](docs/VERIFY.md), which sets `DIGEST`. `/config` and `/downloads` must be writable
by `99:100`: new named volumes already are; for host directories run `sudo chown -R 99:100 <dir>`.

```yaml
services:
  rqbit:
    image: ghcr.io/d10scot/rqbit@sha256:<digest>
    user: "99:100"
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges=true]
    mem_limit: 256m
    restart: unless-stopped
    volumes:
      - rqbit-config:/config
      - /srv/downloads:/downloads   # use the same path in Sonarr and Radarr
    environment:
      # Opens the API to the other containers. It has NO login in this setup: keep it on this private network only.
      RQBIT_HTTP_API_LISTEN_ADDR: "0.0.0.0:3030"
    networks: [arr]
    # No API port is published. Uncomment to accept incoming peers (see "Memory" below first).
    # ports: ["4240:4240"]
  # sonarr and radarr join the same network and mount /srv/downloads at /downloads
networks:
  arr: {}
volumes:
  rqbit-config:
```

No `/tmp` mount is needed. The default command is `server start /downloads`.

## Sonarr and Radarr

Download client type **RQBit**, host `rqbit`, port `3030`, SSL off. rqbit has no categories or labels, so Sonarr and Radarr see
each other's torrents in the client; they only import what they themselves added.

**Seeding goals do not work.** In the sampled client source, the ratio is divided by 1000 before it is compared, and the finish
time is never filled in. So:

- if "Remove Completed" is on for the download client, **leave "Seed Time" (and "Season Pack Seed Time") empty on every indexer** (or turn "Remove Completed" off). Any value counts as met the moment a download
  finishes, and the torrent can then be removed at once;
- a "Seed Ratio" goal is in practice never met (it needs 1000 times the ratio you typed);
- rqbit has no seeding limit of its own, so finished torrents **keep seeding until you remove them**. Set
  `RQBIT_RATELIMIT_UPLOAD` (bytes per second) to bound upload.

## Memory

Measured on 2026-12-22 on **arm64 only** (Docker Desktop VM with 14 CPUs), before the `url` overlay and `cargo auditable`, process memory from `/proc/1/status` and container
memory from `docker stats`. Container memory includes reclaimable file cache during transfers.

| Situation | Process RSS (anonymous) | Container |
| --- | --- | --- |
| Idle, DHT off | 11 MiB (2) | 3 MiB |
| Idle, DHT on, 3 minutes | 12 MiB (2) | 4 MiB |
| 4 GiB torrent, one local peer, downloading then seeding | 14 MiB (4) | up to 127 MiB (file cache) |
| Same, with `--memory 64m` | 12 MiB (2) | 7 MiB, no OOM kill |
| Debian netinst (737 MB) from the public swarm, DHT on | 27 MiB (16) peak | up to 36 MiB |
| 2000-file torrent, one local peer | 15 MiB (4), **2014 open files** | 24 MiB |
| After 20,000 incoming handshakes (about 11,300 distinct peer addresses) | 22 MiB (12) | 135 MiB with cache, 16 MiB at `--memory 64m` |

Method: two containers on an `--internal` network, seeder `rqbit share`, downloader with `initial_peers`, DHT, LSD and
trackers off (the two "DHT on" rows use a normal network).

- The one thing seen to grow without bound is the **peer table**: about 0.8 KiB per distinct incoming address, not released
  while the torrent ran ([upstream #525](https://github.com/ikatson/rqbit/issues/525)). Not publishing port 4240, or
  `RQBIT_TCP_LISTEN_DISABLE=true`, stops incoming peers from filling it (measured: 0 of 20,000 answered, no growth), at the
  cost of being unconnectable. A memory limit with `restart: unless-stopped` bounds it otherwise.
- `RQBIT_RUNTIME_WORKER_THREADS=2`, `RQBIT_RUNTIME_MAX_BLOCKING_THREADS=2` (also the number of parallel disk operations),
  `RQBIT_PEER_LIMIT=20` and `MALLOC_ARENA_MAX=2` changed memory by at most a few MiB in these tests, which had a single peer,
  so none is set by default.
- Not measured: many torrents loaded at once, which is the usual state behind Sonarr and Radarr. Watch `docker stats` before
  relying on a tight limit such as the `mem_limit: 256m` above.
- One file descriptor stays open per file of every torrent. Very large packs need a matching `ulimit -n`.

## Settings

rqbit is configured by flags and `RQBIT_*` variables. `RQBIT_HTTP_API_LISTEN_ADDR` is not set by the image (see above).
The image sets:

| Variable | Value | Note |
| --- | --- | --- |
| `RQBIT_LISTEN_PORT` | `4240` | incoming peers (TCP) |
| `RQBIT_UPNP_PORT_FORWARD_DISABLE` | `true` | **differs from upstream:** rqbit does not ask your router to open the port. Set `false` to restore |
| `RQBIT_SESSION_PERSISTENCE_LOCATION` | `/config/session` | torrent list |
| `HOME`, `XDG_CACHE_HOME`, `XDG_DATA_HOME` | under `/config` | DHT table at `/config/cache/com.rqbit.dht/dht.json` |

Left at upstream defaults: DHT on, Local Peer Discovery on (announces torrents on the local network; `RQBIT_LSD_DISABLE=true`),
mDNS advertisement and the UPnP media server off, uTP off, fast resume off (every start re-checks downloaded data).

`docker stop` shuts down cleanly but the process **exits with code 1**, which is upstream behaviour.

## Build choices

Cargo features built: `webui`, `rust-tls` (plus what the `rqbit` crate always enables: HTTP API, UPnP media server code, watch
folder). Dropped from the upstream default set:

| Feature | Effect |
| --- | --- |
| `postgres` | no Postgres session store; the JSON store is used |
| `prometheus` | no `/metrics` endpoint |
| `default-tls` | replaced by `rust-tls`: TLS is rustls and SHA-1 is aws-lc instead of OpenSSL, so no OpenSSL in the image. Trust roots are the base image's CA bundle |

## Upgrade and backup

Back up `/config` while the container is stopped (`docker cp rqbit:/config - > rqbit-config.tar`), verify the new digest, then
recreate the container. To roll back, restore that backup into an empty volume and run the old digest.

## How patches arrive

The central self-hosted Renovate picks this repository up once `hardening.yaml` is on `main` (not yet observed). DHI base
digests automerge after green checks; rqbit (`APP_VERSION` and `APP_COMMIT`) waits 7 days, patch releases automerge and minor
or major releases wait for review. The web UI and crate versions come from upstream's lockfiles and change only with rqbit. The
weekly rescan sees the operating system packages and the Rust crates (embedded with `cargo auditable`), but not the web UI's
packages (see [docs/known-defects.md](docs/known-defects.md)).

An rqbit version bump **fails the build until the overlay lockfile is regenerated**: run `scripts/update-lock.sh` on the bump
branch and commit `lock/`.

## Licence

The packaging in this repository is Apache-2.0 ([LICENSE](LICENSE)), as is rqbit. The image carries, under
`/usr/share/doc/rqbit/`: rqbit's licence, the notices of the linked Rust crates and the Rust standard library, and those of the
web UI's bundled packages and icon sets. For the two css.gg icons see KD-004.
