# A stock HyperBEAM node at HB_IMAGE_REF: every built-in device, no custom
# device. It stands in for the PermawebOS kernel in rehearsals (the
# images pin the same commit). tools/lib.sh builds it on first use.
FROM erlang:27 AS build
ARG HB_IMAGE_REF
RUN apt-get update \
 && apt-get install -y --no-install-recommends cmake \
 && rm -rf /var/lib/apt/lists/*
RUN curl -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal
ENV PATH="/root/.cargo/bin:${PATH}"
RUN git init -q /hb \
 && cd /hb \
 && git fetch -q --depth 1 https://github.com/permaweb/hyperbeam.git "$HB_IMAGE_REF" \
 && git checkout -q FETCH_HEAD
WORKDIR /hb
# linux/arm64: the kernel's Makefiles hard-code x86 flags.
RUN if [ "$(uname -m)" = "aarch64" ]; then \
      sed -i 's/-msse4.2//' native/secp256k1/Makefile; \
      export MAKEFLAGS="WAMR_BUILD_TARGET=AARCH64"; \
    fi; \
    rebar3 release

FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
      libssl3 libstdc++6 ca-certificates \
    && rm -rf /var/lib/apt/lists/*
COPY --from=build /hb/_build/default/rel/hb /app
WORKDIR /app
COPY stock-start.sh /app/start.sh
CMD ["/app/start.sh"]
