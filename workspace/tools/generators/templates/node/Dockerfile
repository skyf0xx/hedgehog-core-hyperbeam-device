# A minimal HyperBEAM node: the kernel at HB_REF, the core devices it needs
# and the devices in devices/. Every other built-in device is removed. Build
# from the workspace root:
#   docker build -f node/Dockerfile --build-arg HB_REF=<sha> -t my-node .
FROM erlang:27 AS build
RUN apt-get update \
 && apt-get install -y --no-install-recommends cmake \
 && rm -rf /var/lib/apt/lists/*
# elmdb (the LMDB store) is a Rust NIF: cargo is required.
RUN curl -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal
ENV PATH="/root/.cargo/bin:${PATH}"
ARG HB_REF={{hb_ref}}
# The kernel's core devices (the Forge build seeds message, structured,
# httpsig, hmac, did and did-ar; cookie answers every reply) and the
# devices of this workspace. A name keeps its dev_<name>_* helpers too.
ARG KEEP="{{keep}}"
RUN git init -q /hb \
 && cd /hb \
 && git fetch -q --depth 1 https://github.com/permaweb/hyperbeam.git "$HB_REF" \
 && git checkout -q FETCH_HEAD
{{copies}}
WORKDIR /hb/src/preloaded
RUN find . -name 'dev_*.erl' | while read -r f; do \
      b=$(basename "$f" .erl); keep=no; \
      for k in $KEEP; do case "$b" in "$k"|"$k"_*) keep=yes ;; esac; done; \
      [ "$keep" = yes ] || rm "$f"; \
    done
WORKDIR /hb
# On linux/arm64 the kernel's Makefiles hard-code x86 flags; override them.
RUN if [ "$(uname -m)" = "aarch64" ]; then \
      sed -i 's/-msse4.2//' native/secp256k1/Makefile; \
      export MAKEFLAGS="WAMR_BUILD_TARGET=AARCH64"; \
    fi; \
    rebar3 release

# Run: the release ships its own Erlang runtime.
FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
      libssl3 libstdc++6 ca-certificates \
    && rm -rf /var/lib/apt/lists/*
COPY --from=build /hb/_build/default/rel/hb /app
WORKDIR /app
COPY node/config.json node/start.sh /app/
CMD ["/app/start.sh"]
