#!/usr/bin/env node
// Build gate: the binary carries cargo-auditable's dependency list (section .dep-v0), and it names the overlay's versions.
// Usage: check-auditable.js <binary> <lock dir>
'use strict';
const fs = require('fs');
const zlib = require('zlib');
const { execFileSync } = require('child_process');

const [binary, dir] = process.argv.slice(2);
function fail(msg) {
  console.error(`check-auditable: FAIL: ${msg}`);
  process.exit(1);
}
try {
  execFileSync('objcopy', ['--dump-section', '.dep-v0=/tmp/dep.z', binary, '/tmp/dep.discard'], { stdio: 'pipe' });
} catch (e) {
  fail(`no .dep-v0 section in ${binary}: ${String(e.stderr || e.message).trim()}`);
}
const packages = JSON.parse(zlib.inflateSync(fs.readFileSync('/tmp/dep.z'))).packages;
for (const line of fs.readFileSync(`${dir}/changes.txt`, 'utf8').split('\n').filter((l) => l && !l.startsWith('#'))) {
  const [name, , , version] = line.split(' ');
  const found = packages.filter((p) => p.name === name).map((p) => p.version);
  if (found.length !== 1 || found[0] !== version) fail(`dependency list has ${name} ${JSON.stringify(found)}, expected ${version}`);
}
console.log(`check-auditable: ok: ${packages.length} packages listed, including the overlay's versions`);
