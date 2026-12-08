# Dev container for HyperBEAM device work: Erlang/OTP 27, rebar3, cmake and
# Rust (the LMDB store NIF builds with cargo), and the Forge `rebar3 new
# device` template pinned to HB_REF. bin/hbx builds this image on first use.
FROM erlang:27
ARG HB_REF

RUN apt-get update \
 && apt-get install -y --no-install-recommends cmake \
 && rm -rf /var/lib/apt/lists/*
RUN curl -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal
ENV PATH="/root/.cargo/bin:${PATH}"

RUN git init -q /tmp/hb \
 && cd /tmp/hb \
 && git fetch -q --depth 1 https://github.com/permaweb/hyperbeam.git "$HB_REF" \
 && git checkout -q FETCH_HEAD \
 && ./install-template --commit "$HB_REF" \
 && rm -rf /tmp/hb

COPY hbx-entry /usr/local/bin/hbx-entry
ENTRYPOINT ["/usr/local/bin/hbx-entry"]
