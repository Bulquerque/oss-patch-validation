#!/usr/bin/env bash
# Private offline validation kit for posit-dev/great-docs; do not publish entire kit.
# Requires a disposable x86_64 Linux host with Docker (BuildKit), git and public internet for setup.
# No user checkout, secrets, broker credentials, Actions token, host socket, or cache is mounted inside tests.
set -euo pipefail
umask 077
work="$(mktemp -d)"
image="candidate-greatdocs13-$(date +%s):local"
suffix="gd13-$(date +%s)-${BASHPID}"
relay="docs-relay-$suffix"
net="docs-only-$suffix"
relayimage="docs-relay-$suffix:local"
cleanup() {
  docker rm -f "$relay" >/dev/null 2>&1 || :
  docker network rm "$net" >/dev/null 2>&1 || :
  docker image rm "$relayimage" "$image" >/dev/null 2>&1 || :
  test -z "$work" || rm -rf -- "$work"
}
trap cleanup EXIT
mkdir "$work/src"
git -C "$work/src" init --quiet
git -C "$work/src" fetch --no-tags --depth=1 'https://github.com/posit-dev/great-docs.git' 'ae431013398b115cef593c37ec4d109a02784461'
git -C "$work/src" checkout --quiet --detach FETCH_HEAD
test "$(git -C "$work/src" rev-parse HEAD)" = 'ae431013398b115cef593c37ec4d109a02784461'
patchfile="${1:?pass exact local patch path}"
test "$(sha256sum "$patchfile" | cut -d' ' -f1)" = 'ff7e962ea1d20988f5c25dfb809dd00253d0a31cf1529f1cbd5b9f74047209cd'
cp -- "$patchfile" "$work/change.patch"
git -C "$work/src" apply --check --index "$work/change.patch"
git -C "$work/src" apply --index "$work/change.patch"
test "$(git -C "$work/src" write-tree)" = 'b9813c946308a8fce051bc9f9bb7d603733c7f3a'
git -C "$work/src" diff --cached --check
git -C "$work/src" -c user.name='CI local fixture' -c user.email='ci@example.invalid' commit -qm 'Offline verification of revised repeated-cell handling'
test "$(git -C "$work/src" rev-parse HEAD^)" = 'ae431013398b115cef593c37ec4d109a02784461'
test ! -f "$work/src/.env"
printf 'Verified upstream base=%s and candidate tree=%s (%s)\n' 'ae431013398b115cef593c37ec4d109a02784461' 'b9813c946308a8fce051bc9f9bb7d603733c7f3a' 'revised repeated-cell handling'
cat > "$work/Dockerfile" <<'DOCKERFILE'
# syntax=docker/dockerfile:1
FROM python:3.13-bookworm
RUN apt-get update && apt-get install -y --no-install-recommends git make ca-certificates curl nodejs npm libfontconfig1 libglib2.0-0 && rm -rf /var/lib/apt/lists/*
RUN python -m pip --disable-pip-version-check install --no-cache-dir uv==0.13.15
RUN curl -fsSL --retry 2 -o /tmp/quarto.tgz https://github.com/quarto-dev/quarto-cli/releases/download/v1.11.10/quarto-1.11.10-linux-amd64.tar.gz && echo '23e95cb200c729f2b3b73269da21cc6e01e8c267c072bb5a19c1977b87bf591c  /tmp/quarto.tgz' | sha256sum -c - && mkdir /opt/quarto && tar xzf /tmp/quarto.tgz --strip-components=1 -C /opt/quarto && rm /tmp/quarto.tgz && ln -s /opt/quarto/bin/quarto /usr/local/bin/quarto
RUN python - <<'PYD2'
from urllib.request import urlopen
import tarfile,io,hashlib,os
blob=urlopen("https://github.com/d2lang/d2/releases/download/v0.8.2/d2-v0.8.2-linux-amd64.tar.gz").read()
assert hashlib.sha256(blob).hexdigest()=="0ea49e35f17c3ac00ffa5d0a1fa571f5c344cd38127dbaa4bf6158fcd0c7bfb0"
with tarfile.open(fileobj=io.BytesIO(blob),mode="r:gz") as t:
    m,=[m for m in t if m.name.endswith("/bin/d2") and m.isfile()]
    open("/usr/local/bin/d2","wb").write(t.extractfile(m).read())
os.chmod("/usr/local/bin/d2",0o755)
PYD2
RUN quarto --version && d2 --version
RUN useradd --create-home --uid 10001 reviewer
COPY --chown=10001:10001 src /home/reviewer/src
USER 10001:10001
WORKDIR /home/reviewer/src
ENV PATH="/home/reviewer/src/.venv/bin:/usr/local/bin:/usr/bin:/bin" UV_PYTHON_DOWNLOADS=never OPENBLAS_NUM_THREADS=1
RUN uv lock --python /usr/local/bin/python && uv sync --extra dev --frozen --python /usr/local/bin/python && sha256sum uv.lock && .venv/bin/python -m pyright --version
DOCKERFILE
export DOCKER_BUILDKIT=1
docker build --tag "$image" "$work"
run_offline() {
# Keep each failure visible; never describe partial/focused runs as complete.
docker run --rm --network none --cap-drop ALL --security-opt no-new-privileges --pids-limit 1024 --cpus=2 \
  -e PYTEST_XDIST_AUTO_NUM_WORKERS=2 -e UV_OFFLINE=1 -e XDG_CACHE_HOME=/home/reviewer/.cache \
  "$image" bash -c '
    set -uo pipefail
    case "$1" in
      candidate) ;;
      base) git checkout --quiet --detach ae431013398b115cef593c37ec4d109a02784461 || exit 92 ;;
      *) exit 2 ;;
    esac
    test ! -f .env || exit 91
    rc=0
    run() { echo "==> $*"; "$@"; result=$?; echo "result=$result"; if test "$result" != 0; then rc=1; fi; }
    echo "Environment"; python --version; git rev-parse HEAD^{tree}; uv --version
    run quarto --version
    run d2 --version
    run make check-format
    run make type-check-strict
    run .venv/bin/python -m pytest -q tests/test_check_examples.py -rs
    run make test
    run make test-synthetic
    # The named live test is executed separately with real HTTPS; its status is mandatory.
    run .venv/bin/python -m pytest tests/test_integration.py -n auto -m "not network" -rs
    run make quarto-project-diff QUARTO_PROJECT_DIFF_ARGS="--base ae431013398b115cef593c37ec4d109a02784461 --fail-on regression --out /tmp/qd-report"
    test ! -f /tmp/qd-report/report.txt || tail -n 25 /tmp/qd-report/report.txt
    exit "$rc"
  ' offline-suite "$1"
}
offline=0
run_offline candidate || offline=$?
if (( offline != 0 )); then
  baseline=0
  run_offline base || baseline=$?
  printf 'baseline_gate=%s (diagnostic, not a waiver)\n' "$baseline"
fi
printf 'offline_gate=%s\n' "$offline"

# Real public static docs test. No test container can route to the internet. Its only
# reachable peer is a tokenless TCP relay with an immutable target IP and strict TLS SNI.
# The HTTPS stream and certificate are not rewritten. If pages redirect to a different
# hostname, the test fails; never expand this list automatically.
upstream="$(python3 - <<'PYIP'
import socket,ipaddress
candidates=sorted({x[4][0] for x in socket.getaddrinfo("posit-dev.github.io",443,socket.AF_INET,socket.SOCK_STREAM)})
print(next(s for s in candidates if ipaddress.ip_address(s).is_global))
PYIP
)"
mkdir "$work/relay"
cat > "$work/relay/haproxy.cfg" <<EOF
global
  log stdout format raw local0
defaults
  mode tcp
  log global
  timeout connect 10s
  timeout client 45s
  timeout server 45s
frontend publicdocs
  bind *:443
  tcp-request inspect-delay 5s
  tcp-request content accept if { req.ssl_hello_type 1 } { req.ssl_sni -i posit-dev.github.io }
  tcp-request content reject if { req.ssl_hello_type 1 }
  tcp-request content reject if WAIT_END
  default_backend pages
backend pages
  server readonlydocs $upstream:443
EOF
cat > "$work/relay/Dockerfile" <<'RELAYFILE'
FROM haproxy:3.2-alpine
COPY --chmod=0444 haproxy.cfg /usr/local/etc/haproxy/haproxy.cfg
USER 65534:65534
RELAYFILE
live=0
run_public_test() {
  docker network create --internal "$net" >/dev/null || return $?
  docker build --tag "$relayimage" "$work/relay" || return $?
  docker create --name "$relay" --network bridge --read-only --tmpfs /tmp --cap-drop ALL \
    --security-opt no-new-privileges --sysctl net.ipv4.ip_unprivileged_port_start=443 \
    "$relayimage" haproxy -db -f /usr/local/etc/haproxy/haproxy.cfg >/dev/null || return $?
  docker network connect --alias posit-dev.github.io "$net" "$relay" || return $?
  docker start "$relay" >/dev/null || return $?
  docker run --rm --network "$net" --cap-drop ALL --security-opt no-new-privileges \
    --pids-limit 256 --cpus=1 "$image" bash -c '
      set -euo pipefail
      # Keep selection exhaustive. If the suite gains any other live test, stop for review.
      expected="tests/test_integration.py::test_skill_install_from_url_live"
      collected="$(.venv/bin/python -m pytest tests/test_integration.py --collect-only -q -m network | grep "^tests/")"
      test "$collected" = "$expected"
      .venv/bin/python -m pytest -v "$expected"
    '
}
run_public_test || live=$?
printf 'offline_gate=%s public_docs_gate=%s\n' "$offline" "$live"
test "$offline" -eq 0 && test "$live" -eq 0
