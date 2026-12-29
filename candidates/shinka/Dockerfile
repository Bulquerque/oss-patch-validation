FROM rust:1-bookworm AS rusttools
RUN rustup component add rustfmt
FROM python:3.11-bookworm
COPY --from=rusttools /usr/local/cargo /usr/local/cargo
COPY --from=rusttools /usr/local/rustup /usr/local/rustup
ENV RUSTUP_HOME=/usr/local/rustup PATH=/usr/local/cargo/bin:$PATH
RUN apt-get update && apt-get install -y --no-install-recommends libgomp1 git ca-certificates build-essential nodejs && node --version && rm -rf /var/lib/apt/lists/* && python -m pip install --no-cache-dir uv==0.13.15
RUN useradd --create-home --uid 10001 reviewer && mkdir -p /src && chown reviewer:reviewer /src
USER reviewer
ENV HOME=/home/reviewer UV_PYTHON_DOWNLOADS=never PYTHONUNBUFFERED=1
WORKDIR /src
RUN git init --quiet && git fetch --quiet --depth=1 https://github.com/SakanaAI/ShinkaEvolve.git c0eeef7d873c42d8bbbe558b01b0aa52fadeefa7 && git checkout --quiet --detach FETCH_HEAD && test "$(git rev-parse HEAD)" = c0eeef7d873c42d8bbbe558b01b0aa52fadeefa7
RUN uv sync --locked --dev --no-cache --python /usr/local/bin/python
COPY candidate.patch /tmp/review-candidate.patch
COPY run.sh /tmp/review-run.sh
ENV PATH=/src/.venv/bin:$PATH
ENTRYPOINT ["/bin/bash","/tmp/review-run.sh"]
