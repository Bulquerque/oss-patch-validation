#!/usr/bin/env bash
# Private offline validation kit for marketcalls/openalgo; do not publish entire kit.
# Requires a disposable x86_64 Linux host with Docker (BuildKit), git and public internet for setup.
# No user checkout, secrets, broker credentials, Actions token, host socket, or cache is mounted inside tests.
set -euo pipefail
umask 077
work="$(mktemp -d)"
image="candidate-openalgo06-$(date +%s):local"
cleanup() { test -z "$work" || rm -rf -- "$work"; docker image rm "$image" >/dev/null 2>&1 || :; }
trap cleanup EXIT
mkdir "$work/src"
git -C "$work/src" init --quiet
git -C "$work/src" fetch --no-tags --depth=1 'https://github.com/marketcalls/openalgo.git' 'd043002c976089f16d903448eb170219d27e2c14'
git -C "$work/src" checkout --quiet --detach FETCH_HEAD
test "$(git -C "$work/src" rev-parse HEAD)" = 'd043002c976089f16d903448eb170219d27e2c14'
patchfile="${1:?pass exact local patch path}"
test "$(sha256sum "$patchfile" | cut -d' ' -f1)" = 'aa1422bae998bdc70f9aceb698ecc93016ef264d48ea29fad13f2da614b9022e'
cp -- "$patchfile" "$work/change.patch"
git -C "$work/src" apply --check --index "$work/change.patch"
git -C "$work/src" apply --index "$work/change.patch"
test "$(git -C "$work/src" write-tree)" = 'df0c9228c846805244e9b5c1dc904cf6d1b8d515'
git -C "$work/src" diff --cached --check
git -C "$work/src" -c user.name='CI local fixture' -c user.email='ci@example.invalid' commit -qm 'Offline verification of db3a1a4604a3b1d7dab437d53b64541db0a974b9'
test "$(git -C "$work/src" rev-parse HEAD^)" = 'd043002c976089f16d903448eb170219d27e2c14'
test ! -f "$work/src/.env"
printf 'Verified upstream base=%s and candidate tree=%s (authored commit %s)\n' 'd043002c976089f16d903448eb170219d27e2c14' 'df0c9228c846805244e9b5c1dc904cf6d1b8d515' 'db3a1a4604a3b1d7dab437d53b64541db0a974b9'
cat > "$work/Dockerfile" <<'DOCKERFILE'
# syntax=docker/dockerfile:1
FROM python:3.12-bookworm
RUN apt-get update && apt-get install -y --no-install-recommends git make ca-certificates curl libzmq5 && rm -rf /var/lib/apt/lists/*
RUN python -m pip --disable-pip-version-check install --no-cache-dir uv==0.13.15
RUN useradd --create-home --uid 10001 reviewer
COPY --chown=10001:10001 src /home/reviewer/src
USER 10001:10001
WORKDIR /home/reviewer/src
ENV PATH="/home/reviewer/src/.venv/bin:/usr/local/bin:/usr/bin:/bin" UV_PYTHON_DOWNLOADS=never OPENBLAS_NUM_THREADS=1
RUN echo '9eabc0b11fac2492aa934ec2e2dfc57090e1b5d5637340eba96e579ab2959e26  uv.lock' | sha256sum -c - && uv sync --locked --dev --no-install-project --no-build --python /usr/local/bin/python
DOCKERFILE
export DOCKER_BUILDKIT=1
docker build --tag "$image" "$work"
# Keep each failure visible; never describe partial/focused runs as complete.
docker run --rm --network none --cap-drop ALL --security-opt no-new-privileges --pids-limit 1024 --cpus=2 \
  -e PYTEST_XDIST_AUTO_NUM_WORKERS=2 -e UV_OFFLINE=1 -e XDG_CACHE_HOME=/home/reviewer/.cache \
  "$image" bash -c '
    set -uo pipefail
    test ! -f .env || exit 91
    rc=0
    run() { echo "==> $*"; "$@"; result=$?; echo "result=$result"; if test "$result" != 0; then rc=1; fi; }
    echo "Environment"; python --version; git rev-parse HEAD^{tree}; uv --version
    run .venv/bin/ruff check portfolio/walkforward.py test/test_portfolio_engine.py
    run .venv/bin/python -m pytest -q test/test_portfolio_engine.py test/test_portfolio_service.py test/test_portfolio_api.py --timeout=60
    run .venv/bin/python -m pytest test/test_log_location.py test/test_navigation_update.py test/test_python_editor.py test/test_rate_limits_simple.py test/test_logout_csrf.py test/test_auth_logout.py test/test_auth_resume.py test/test_auth_upsert_multisession.py test/sandbox/test_execution_backlog.py test/test_event_bus_bounded.py test/test_telegram_api_contract.py test/test_multi_option_greeks_regression.py test/test_history_format.py -v --timeout=60
    exit "$rc"
  '
