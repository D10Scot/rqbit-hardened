# Known defects

## Upstream defects carried

No upstream patch is carried. `UD-` rows are upstream defects; `KD-` rows are gaps in this packaging.

| ID | Defect | Evidence (file:line or run URL) | Impact | Status | Since |
| --- | --- | --- | --- | --- | --- |
| UD-001 | The peer table of a torrent grows with every new incoming address and was not seen to shrink. v9.1.0 does bound the pending handshakes in the accept loop. | upstream issues #525, #667 (fix not merged when sampled); `crates/librqbit/src/session.rs` `task_listener`; measured: 20,000 handshakes gave 11,265 peers and anonymous memory 4 to 12 MiB | Memory grows on a busy public port; reports upstream of hundreds of MB. | open (upstream). Mitigations in the README | 2026-12-22 |
| UD-002 | One open file descriptor per file of each torrent. | upstream #703, #766, #350; measured: 2014 descriptors for a 2000-file torrent | Large packs can exhaust `ulimit -n`. | open (upstream) | 2026-12-22 |
| UD-003 | The API is unauthenticated in the only configuration Sonarr and Radarr can use, accepts any absolute `output_folder`, and accepts cross-origin POSTs. | `crates/librqbit/src/session.rs` (`output_folder`); cross-origin POST with `output_folder=/config/...` accepted by the built image | Anyone or any web page that can reach port 3030 can write and delete under the writable paths and make rqbit fetch URLs. | open; contained by not exposing the port (README) | 2026-12-22 |
| UD-004 | Sonarr's and Radarr's rqbit client divides the ratio by 1000 and never sets the finish time. | `RQBit.cs` `GetItems` in both projects, as sampled on 2026-12-22 | Ratio goals are practically never met; any seed-time goal is met immediately. | open (Sonarr/Radarr) | 2026-12-22 |
| UD-005 | `docker stop` ends with exit code 1. | `crates/rqbit/src/main.rs` (`bail!("cancelled")`) | Orchestrators may log a stop as a failure. | open (upstream) | 2026-12-22 |
| KD-001 | **The vulnerability gate is red** on `url` 2.5.8, RUSTSEC-2026-0592 (stack overflow in `Url::origin()` on nested `blob:` URLs, fixed in 2.5.9). The advisory has no score; its alias GHSA-hrj5-67jp-wqp9 returns 404 from api.osv.dev, so the gate cannot rate it and fails closed. `url` is linked. A text search of the workspace and the linked crates found no call to `.origin()` outside `url` itself, so it appears unreachable; macro-generated calls would not be found. | `scan_tools.py osvgate` on upstream's lockfiles | The pull request cannot merge and nothing is published. | open; owner decision. No exception or version override has been added | 2026-12-22 |
| KD-002 | Advisories reported but not blocking, in crates linked into the binary. `parse_duration` 2.1.1 RUSTSEC-2021-0041 (7.5, no fix): called only to parse command-line and environment values, so not reachable from the network. `ringbuf` 0.4.8 RUSTSEC-2026-0293 (needs a panicking destructor). `serde_json` 1.0.154 RUSTSEC-2026-0649, -0650 (the `raw_value` feature is on; whether an untrusted-input path reaches them is not established) and -0659 (needs a map with `bool` keys; none found in the workspace). `chrono` is marked unmaintained (RUSTSEC-2026-0543). In the lockfile but not linked: `cookie`, `crypto-hash`, `glib`, `humantime`, `libsqlite3-sys`, `proc-macro-error`. | `cargo tree -i`, both Linux targets; OSV | Fixes arrive with upstream's lockfile. | open | 2026-12-22 |
| KD-003 | Trivy and Grype cannot see the Rust crates or web packages inside the binary (no `cargo auditable` data), so the SBOM does not list them and the weekly rescan of the published image is blind to them. The OSV gate on upstream's lockfiles runs on builds only. | `Dockerfile` | A new advisory in a crate is noticed at the next build (weekly), not by the rescan issue. | open; `cargo auditable` would close it | 2026-12-22 |
| KD-004 | The web UI bundles two css.gg icons (`CgLink`, `CgFileAdd`) through react-icons, which lists the set as MIT. The licence file at the revision react-icons 5.7.0 was built from (css.gg 2.1.4) instead restricts commercial use and derivative works for versions from 2.1.2. | `notices/react-icons-sets.txt` | Licence of two icons in a redistributed image is unclear. | open; owner decision | 2026-12-22 |
| KD-005 | No `HEALTHCHECK`: the binary has no probe mode. | `Dockerfile` | Orchestrators cannot see liveness from the image alone; smoke probes `GET /`. | accepted | 2026-12-22 |
| KD-006 | The Rust standard library notices are committed from Rust 1.100.1, because the DHI toolchain image ships none, and `notices/react-icons-sets.txt` matches react-icons 5.7.0. Neither is updated automatically; a new icon set fails the build, a new version of a listed set does not. | `notices/`, `scripts/notices.sh` | Notices can go stale after a bump. | open | 2026-12-22 |
| KD-007 | Unobserved: the amd64 image has not been built or run outside CI, and memory was measured on arm64 only. | | amd64 behaviour is unverified until CI runs. | open | 2026-12-22 |

## Deviations from STANDARD.md

None recorded in `hardening.yaml` (`exceptions` is empty).

| ID | Defect | Evidence (file:line or run URL) | Impact | Status | Since |
| --- | --- | --- | --- | --- | --- |
