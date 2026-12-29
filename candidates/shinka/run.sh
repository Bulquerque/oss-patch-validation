#!/usr/bin/env bash
set -euo pipefail
test "$(git rev-parse HEAD)" = c0eeef7d873c42d8bbbe558b01b0aa52fadeefa7
printf '%s  %s\n' 48ee32d828dfb23603155cc81fffbe8929c85d6dc899e11a20833707b3e36230 /tmp/review-candidate.patch | sha256sum -c -
case "${1:?pass candidate or base}" in
  candidate)
  git apply --check /tmp/review-candidate.patch
  git apply /tmp/review-candidate.patch
  test "$(git hash-object shinka/utils/eval_stop.py)" = 91220c90755ae64889011d04acfb22c6ccc1dff5
  test "$(git hash-object tests/test_eval_stop_scale.py)" = 9dc4dc921da125126206ffdad850bffa27a4f040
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
record ruff check tests --exclude tests/file.py
record mypy --follow-imports=skip --ignore-missing-imports tests/test_*.py tests/conftest.py
record pytest -q -m 'not requires_secrets and not models_dev_live' --cov=shinka --cov-report=term-missing --cov-report=xml:/tmp/coverage.xml
exit "$failed"
