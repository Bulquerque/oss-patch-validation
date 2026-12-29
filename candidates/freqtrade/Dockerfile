FROM python:3.12-bookworm
RUN apt-get update && apt-get install -y --no-install-recommends libgomp1 git ca-certificates build-essential && rm -rf /var/lib/apt/lists/* && python -m pip install --no-cache-dir uv==0.13.15
RUN useradd --create-home --uid 10001 reviewer && mkdir -p /src && chown reviewer:reviewer /src
USER reviewer
ENV HOME=/home/reviewer UV_PYTHON_DOWNLOADS=never PYTHONUNBUFFERED=1
WORKDIR /src
RUN git init --quiet && git fetch --quiet --depth=1 https://github.com/freqtrade/freqtrade.git c427952b833b24d81d92d1118628de7d2ccfcb00 && git checkout --quiet --detach FETCH_HEAD && test "$(git rev-parse HEAD)" = c427952b833b24d81d92d1118628de7d2ccfcb00
RUN uv venv --python /usr/local/bin/python && uv pip install --no-cache --torch-backend=cpu -r requirements-dev.txt && uv pip install --no-cache -e ft_client/ -e .
COPY candidate.patch /tmp/review-candidate.patch
COPY run.sh /tmp/review-run.sh
ENV PATH=/src/.venv/bin:$PATH
ENTRYPOINT ["/bin/bash","/tmp/review-run.sh"]
