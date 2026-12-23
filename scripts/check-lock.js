#!/usr/bin/env node
// Build gate for the overlay lockfile (lock/). Usage: check-lock.js <upstream Cargo.lock> <lock dir>
// Passes only if (1) upstream's lockfile is the one the overlay was generated from, and (2) the overlay is exactly that file
// with the version and checksum of the packages listed in <lock dir>/changes.txt replaced, and nothing else.
'use strict';
const fs = require('fs');
const crypto = require('crypto');

const [upstreamPath, dir] = process.argv.slice(2);
function fail(msg) {
  console.error(`check-lock: FAIL: ${msg}. Regenerate with scripts/update-lock.sh (see docs/known-defects.md KD-001).`);
  process.exit(1);
}
const upstream = fs.readFileSync(upstreamPath, 'utf8');
const want = fs.readFileSync(`${dir}/upstream.sha256`, 'utf8').trim();
const got = crypto.createHash('sha256').update(upstream).digest('hex');
if (got !== want) fail(`upstream Cargo.lock is ${got}, the overlay was generated from ${want}`);

const changes = fs.readFileSync(`${dir}/changes.txt`, 'utf8').split('\n').filter((l) => l && !l.startsWith('#'));
if (changes.length === 0) fail('changes.txt lists no change');
let expected = upstream;
for (const line of changes) {
  const [name, oldVersion, oldSum, newVersion, newSum, ...rest] = line.split(' ');
  if (!newSum || rest.length) fail(`bad line in changes.txt: ${line}`);
  const entry = (version, sum) =>
    `name = "${name}"\nversion = "${version}"\nsource = "registry+https://github.com/rust-lang/crates.io-index"\nchecksum = "${sum}"\n`;
  const parts = expected.split(entry(oldVersion, oldSum));
  if (parts.length !== 2) fail(`upstream Cargo.lock has no single entry for ${name} ${oldVersion} with that checksum`);
  expected = parts.join(entry(newVersion, newSum));
}
if (fs.readFileSync(`${dir}/Cargo.lock`, 'utf8') !== expected) {
  fail('lock/Cargo.lock differs from upstream by more than the changes in changes.txt');
}
console.log(`check-lock: ok: overlay = upstream plus ${changes.length} listed package change(s)`);
