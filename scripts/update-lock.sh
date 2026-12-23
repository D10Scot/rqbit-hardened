#!/usr/bin/env bash
# Regenerate lock/ for the pinned upstream commit: upstream's Cargo.lock with url raised to URL_VERSION and only what that
# forces. Run after every APP_VERSION bump (needs git, cargo, node and network; run it from anywhere).
set -euo pipefail

URL_VERSION=2.5.9
PACKAGES="url form_urlencoded" # url 2.5.9 requires form_urlencoded ^1.2.3

repo="$(cd "$(dirname "$0")/.." && pwd)"
commit="$(sed -n 's/^ARG APP_COMMIT=//p' "${repo}/Dockerfile")"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT

git -C "${work}" init -q src
git -C "${work}/src" fetch -q --depth 1 https://github.com/ikatson/rqbit.git "${commit}"
git -C "${work}/src" checkout -q FETCH_HEAD
cp "${work}/src/Cargo.lock" "${work}/upstream.lock"
# Run from outside the upstream tree so that its .cargo/config.toml is not read.
cd "${work}"
cargo update --manifest-path "${work}/src/Cargo.toml" -p url --precise "${URL_VERSION}"
# cargo also re-points unrelated dependency edges. Keep only the entries the bump forces; `--locked` below proves the
# result is complete.
node -e '
const fs = require("fs"), crypto = require("crypto");
const [work, out, ...names] = process.argv.slice(1);
const upstream = fs.readFileSync(`${work}/upstream.lock`, "utf8");
const updated = fs.readFileSync(`${work}/src/Cargo.lock`, "utf8");
const entry = (text, name) => {
  const m = text.match(new RegExp(`name = "${name}"\nversion = "([^"]+)"\nsource = "[^"]+"\nchecksum = "([0-9a-f]{64})"\n`, "g"));
  if (!m || m.length !== 1) throw new Error(`expected one ${name} entry`);
  const [, version, sum] = m[0].match(/version = "([^"]+)"[\s\S]*checksum = "([0-9a-f]{64})"/);
  return { text: m[0], version, sum };
};
let overlay = upstream;
const lines = ["# package old-version old-checksum new-version new-checksum (written by scripts/update-lock.sh)"];
for (const name of names) {
  const a = entry(upstream, name), b = entry(updated, name);
  overlay = overlay.replace(a.text, b.text);
  lines.push([name, a.version, a.sum, b.version, b.sum].join(" "));
}
fs.writeFileSync(`${out}/Cargo.lock`, overlay);
fs.writeFileSync(`${out}/changes.txt`, lines.join("\n") + "\n");
fs.writeFileSync(`${out}/upstream.sha256`, crypto.createHash("sha256").update(upstream).digest("hex") + "\n");
' "${work}" "${repo}/lock" ${PACKAGES}
cp "${repo}/lock/Cargo.lock" "${work}/src/Cargo.lock"
cargo metadata --locked --format-version 1 --manifest-path "${work}/src/Cargo.toml" > /dev/null
node "${repo}/scripts/check-lock.js" "${work}/upstream.lock" "${repo}/lock"
