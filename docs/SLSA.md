# SLSA statement

- **Mode:** S (source build). Upstream source is public (Apache-2.0) and builds from committed lockfiles (Cargo.lock and package-lock.json). DHI has no rqbit image (Mode W impossible), and upstream's release binaries carry no signature or provenance to verify (Mode R would be weaker).
- **SLSA claim:** Designed for L3, not observed: no image has been published and verified yet.
- **Upstream assurance:** DHI base images are checked on every build against their SLSA Build L3
  provenance and verification summary (see the `verify-bases` job summary). The upstream project
  is pinned by commit (`APP_COMMIT`); its tags are not signed and it makes no SLSA claim of its own. Crates install from
  `lock/Cargo.lock` (upstream's `Cargo.lock` with the changes in `lock/changes.txt`) and npm packages from upstream's
  `package-lock.json`, both with checksums; the build after those two
  downloads has no network.
  - Central workflows: `v0.3.0` (`d51fee34dd3a6a018070d9a54e611533af68d0ba`).
- **Deviations:** see [known-defects.md](known-defects.md).

Signing and attestation happen only inside `D10Scot/hardened-images/.github/workflows/publish-image.yml`,
on GitHub-hosted runners, keyless via GitHub OIDC. This repository can influence the build only
through the declared inputs of that workflow.
