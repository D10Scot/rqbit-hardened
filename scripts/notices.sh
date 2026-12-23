#!/usr/bin/env bash
# Licence notices of everything linked or bundled into the image (STANDARD 9.1). Runs in the build stage, offline.
# Usage: notices.sh <out dir>  (files land in <out>/rqbit/)
# Fails if a linked crate or bundled web package has no licence text and none is committed under /notices.
set -euo pipefail
out="$1/rqbit"
mkdir -p "${out}/crates" "${out}/web"
cd /src

install -m 0444 LICENSE "${out}/LICENSE"
# The DHI toolchain image ships an empty /usr/share/doc/rustc, so the standard library texts are committed.
install -m 0444 /notices/rust-standard-library.txt "${out}/rust-standard-library.txt"

has_notice() { # <dir>; copies its licence files into <dest>, returns 1 if there are none
  local f found=1
  for f in "$1"/*; do
    case "${f##*/}" in
      [Ll][Ii][Cc][Ee][Nn][CcSs][Ee]* | [Cc][Oo][Pp][Yy][Ii][Nn][Gg]* | [Cc][Oo][Pp][Yy][Rr][Ii][Gg][Hh][Tt]* | NOTICE* | UNLICENSE*)
        if [ -f "${f}" ]; then install -D -m 0444 "${f}" "$2/${f##*/}"; found=0; fi ;;
    esac
  done
  return "${found}"
}

# Linked crates: the normal (not build, not dev) dependency tree of the exact target and features that were built.
host="$(rustc -vV | sed -n 's/^host: //p')"
cargo tree --locked --offline -p rqbit --no-default-features --features webui,rust-tls --target "${host}" \
  -e normal --prefix none -f '{p}' | sed 's/ (\*)$//; s/ (proc-macro)$//' | sort -u > /tmp/crates
: > "${out}/crates.txt"
missing=0
while read -r name version rest; do
  case "${rest}" in *"(/src/"*) continue ;; esac # workspace members: covered by the rqbit LICENSE
  version="${version#v}"
  echo "${name} ${version}" >> "${out}/crates.txt"
  srcdir=("${CARGO_HOME}"/registry/src/*/"${name}-${version}")
  [ -d "${srcdir[0]}" ] || { echo "notices: no source directory for ${name} ${version}" >&2; exit 1; }
  if ! has_notice "${srcdir[0]}" "${out}/crates/${name}-${version}"; then
    if [ -f "/notices/${name}-${version}.txt" ]; then
      install -D -m 0444 "/notices/${name}-${version}.txt" "${out}/crates/${name}-${version}/LICENSE"
    else
      echo "notices: ${name} ${version} ships no licence file and /notices/${name}-${version}.txt does not exist" >&2
      missing=1
    fi
  fi
done < /tmp/crates

# Web UI: the packages vite actually bundles, read from the source map of a second, identical build, plus the two that
# contribute CSS or runtime code without appearing there.
( cd crates/librqbit/webui
  vite="$(node -p 'require("path").dirname(require.resolve("vite/package.json"))')/bin/vite.js"
  node "${vite}" build --sourcemap --outDir /tmp/webmap > /dev/null )
node -e '
const fs=require("fs"),path=require("path");
const names=new Set(["tailwindcss","vite"]);
let maps=0;
for (const f of fs.readdirSync("/tmp/webmap/assets")) {
  if (!f.endsWith(".js.map")) continue;
  maps++;
  for (const s of JSON.parse(fs.readFileSync("/tmp/webmap/assets/"+f)).sources) {
    const i=s.lastIndexOf("node_modules/");
    if (i<0) continue;
    const p=s.slice(i+13).split("/");
    names.add(p[0].startsWith("@") ? p[0]+"/"+p[1] : p[0]);
  }
}
if (!maps || !names.has("react")) { console.error("notices: the source map does not list react; cannot tell what is bundled"); process.exit(1); }
console.log([...names].sort().join("\n"));
' > /tmp/web
while read -r pkg; do
  dir="node_modules/${pkg}"
  [ -d "${dir}" ] || dir="crates/librqbit/webui/node_modules/${pkg}"
  [ -f "${dir}/package.json" ] || { echo "notices: bundled package ${pkg} is not installed" >&2; exit 1; }
  echo "${pkg} $(node -p 'require(require("path").resolve(process.argv[1])).version' "${dir}/package.json")" >> "${out}/web.txt"
  if ! has_notice "${dir}" "${out}/web/${pkg}"; then
    flat="${pkg//\//__}"
    if [ -f "/notices/web-${flat}.txt" ]; then
      install -D -m 0444 "/notices/web-${flat}.txt" "${out}/web/${pkg}/LICENSE"
    else
      echo "notices: web package ${pkg} ships no licence file and /notices/web-${flat}.txt does not exist" >&2
      missing=1
    fi
  fi
done < /tmp/web

# react-icons' own licence file only names the licence of each icon set; the set texts are committed here. A new set
# imported by upstream must be added to that file first.
grep -rhoE 'react-icons/[a-z0-9]+' crates/librqbit/webui/src | sed 's|.*/||' | sort -u > /tmp/sets
[ -s /tmp/sets ] || { echo "notices: no react-icons import found; cannot tell which icon sets ship" >&2; exit 1; }
while read -r set; do
  grep -q "^== react-icons/${set} " /notices/react-icons-sets.txt \
    || { echo "notices: icon set react-icons/${set} has no entry in /notices/react-icons-sets.txt" >&2; missing=1; }
done < /tmp/sets
install -m 0444 /notices/react-icons-sets.txt "${out}/web/react-icons-sets.txt"

[ "${missing}" = 0 ] || exit 1
echo "notices: $(wc -l < "${out}/crates.txt") crates, $(wc -l < "${out}/web.txt") web packages"
