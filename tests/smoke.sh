#!/usr/bin/env bash
# Extra probes run by the central smoke job after the readiness check (env: IMAGE, CONTAINER, PORTS).
set -euo pipefail

fail() { echo "smoke.sh: FAIL: $*" >&2; exit 1; }
api=http://127.0.0.1:3030

want="$(docker inspect -f '{{index .Config.Labels "org.opencontainers.image.version"}}' "${IMAGE}")"
want="${want#v}"
got="$(curl -sf --max-time 10 "${api}/")" || fail "GET / on the API failed"
case "${got}" in
  *"\"version\":\"${want}\""*) echo "smoke.sh: ok: API reports version ${want}" ;;
  *) fail "label version ${want} but the API root does not report it: ${got:0:200}" ;;
esac

# The image must not open the unauthenticated API by itself: the listen address is left to the operator (this smoke run
# sets it through hardening.yaml smoke.env).
imgenv="$(docker image inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "${IMAGE}")" || fail "cannot read the image's environment"
grep -q '^RQBIT_' <<< "${imgenv}" || fail "probe control: no RQBIT_ variable in the image environment, so this check proves nothing"
if grep -q '^RQBIT_HTTP_API_LISTEN_ADDR=' <<< "${imgenv}"; then
  fail "the image sets RQBIT_HTTP_API_LISTEN_ADDR; upstream's loopback default must apply"
fi
echo "smoke.sh: ok: image does not set the API listen address"

# The web UI is compiled into the binary by upstream's build.rs.
for f in "" assets/index.js assets/index.css assets/logo.svg; do
  n="$(curl -sf --max-time 10 "${api}/web/${f}" | wc -c)" || fail "web UI /web/${f} not served"
  test "${n}" -gt 100 || fail "web UI /web/${f} is only ${n} bytes"
done
echo "smoke.sh: ok: web UI served"

# Torrent creation through the API stays off (it would read any path the container user can read).
code="$(curl -s --max-time 10 -o /dev/null -w '%{http_code}' -X POST --data-binary /config "${api}/torrents/create")"
test "${code}" = "403" || fail "POST /torrents/create returned ${code}, expected 403"
echo "smoke.sh: ok: torrent creation via the API is refused"

# The dependency-free feature set: no prometheus endpoint.
code="$(curl -s --max-time 10 -o /dev/null -w '%{http_code}' "${api}/metrics")"
test "${code}" = "404" || fail "GET /metrics returned ${code}, expected 404 (prometheus feature is not built)"

# Session state and the DHT table must land under /config, the writable volume. The DHT file is written every 60 s, so
# only the log line naming its path is checked.
docker cp "${CONTAINER}:/config/session" - > /dev/null || fail "/config/session was not created"
grep -q '/config/cache/com.rqbit.dht/dht.json' <<< "$(docker logs "${CONTAINER}" 2>&1)" || fail "DHT state is not stored under /config"
echo "smoke.sh: ok: state is under /config"

# No shell and no package manager (STANDARD 9.1). "Absent" means the daemon says "Could not find the file"; any other
# docker cp failure fails the probe, and a positive control proves docker cp can see a file that must exist.
docker cp "${CONTAINER}:/usr/bin/rqbit" - > /dev/null \
  || fail "probe control: docker cp cannot read /usr/bin/rqbit, so absence probes prove nothing"
for f in /bin/sh /bin/bash /usr/bin/apt /usr/bin/dpkg /usr/bin/node; do
  if err="$(docker cp "${CONTAINER}:${f}" - 2>&1 > /dev/null)"; then fail "${f} exists in the image"; fi
  case "${err}" in
    *"Could not find the file"*) ;;
    *) fail "probing ${f} failed for a reason other than absence: ${err}" ;;
  esac
done
echo "smoke.sh: ok: no shell, package manager or node"

for f in LICENSE rust-standard-library.txt crates.txt web.txt web/react-icons-sets.txt web/react/LICENSE; do
  docker cp "${CONTAINER}:/usr/share/doc/rqbit/${f}" - > /dev/null || fail "licence notice ${f} missing from the image"
done
docker cp "${CONTAINER}:/etc/ssl/certs/ca-certificates.crt" - > /dev/null || fail "no CA bundle: https trackers would fail"
echo "smoke.sh: ok: licence notices and CA bundle present"
