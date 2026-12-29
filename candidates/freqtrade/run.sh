#!/usr/bin/env bash
set -euo pipefail
test "$(git rev-parse HEAD)" = c427952b833b24d81d92d1118628de7d2ccfcb00
printf '%s  %s\n' e0138a5c620e391613728d9996c1626064d29c17aa435eea14aefdbf725e6811 /tmp/review-candidate.patch | sha256sum -c -
case "${1:?pass candidate or base}" in
  candidate)
  git apply --check /tmp/review-candidate.patch
  git apply /tmp/review-candidate.patch
  test "$(git hash-object freqtrade/data/metrics.py)" = c41377ab796776e821f0ea72a4ab6708ad4e03ef
  test "$(git hash-object tests/data/test_metrics.py)" = 26039c4830ae7a7fb1e1661939536d6087215135
  git diff --check
  ;;
  base) test -z "$(git status --porcelain --untracked-files=no)" ;;
  *) exit 2 ;;
esac
export OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 MKL_NUM_THREADS=1
python -V; python -c "import socket; socket.socket(socket.AF_UNIX).close(); print('local AF_UNIX available')"
failed=0
record() {
  local rc=0
  "$@" || rc=$?
  printf '[result] %q: %d\n' "$1" "$rc"
  if (( rc != 0 )); then failed=1; fi
}
record python build_helpers/freqtrade_client_version_align.py
record ruff check .
record ruff format --check
record pytest --random-order --random-order-seed=689535 --durations 20 -n 2
exit "$failed"
