FROM node:22-slim AS nodejs

FROM elixir:1.20.4-otp-29 AS builder

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# 使用中科大/清华 Debian 源加速 apt
RUN echo "Types: deb" > /etc/apt/sources.list.d/debian.sources && \
    echo "URIs: http://mirrors.ustc.edu.cn/debian" >> /etc/apt/sources.list.d/debian.sources && \
    echo "Suites: trixie trixie-updates" >> /etc/apt/sources.list.d/debian.sources && \
    echo "Components: main" >> /etc/apt/sources.list.d/debian.sources && \
    echo "Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg" >> /etc/apt/sources.list.d/debian.sources && \
    echo "" >> /etc/apt/sources.list.d/debian.sources && \
    echo "Types: deb" >> /etc/apt/sources.list.d/debian.sources && \
    echo "URIs: http://mirrors.ustc.edu.cn/debian-security" >> /etc/apt/sources.list.d/debian.sources && \
    echo "Suites: trixie-security" >> /etc/apt/sources.list.d/debian.sources && \
    echo "Components: main" >> /etc/apt/sources.list.d/debian.sources && \
    echo "Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg" >> /etc/apt/sources.list.d/debian.sources && \
    rm -f /etc/apt/sources.list && \
    apt-get update && \
    apt-get install -y ca-certificates brotli curl git && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

# 从 node 镜像直接复制 Node.js 和 npm，免去外网 nodesource 下载风险
COPY --from=nodejs /usr/local/bin/node /usr/local/bin/node
COPY --from=nodejs /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s /usr/local/lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm && \
    ln -s /usr/local/lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx

RUN mix local.rebar --force && \
    mix local.hex --force

# Hex 2.7+ 已废弃 HEX_CDN，改用 HEX_MIRROR_URL / HEX_TRUSTED_MIRROR_URL 走 upyun 国内镜像；
# 保留 HEX_CDN 以兼容旧版 Hex；降低 HTTP 并发避免镜像源限流。
ENV MIX_ENV=prod \
    HEX_CDN="https://hexpm.upyun.com" \
    HEX_MIRROR_URL="https://hexpm.upyun.com" \
    HEX_TRUSTED_MIRROR_URL="https://hexpm.upyun.com" \
    HEX_HTTP_CONCURRENCY="2"

WORKDIR /opt/app/elixir

COPY elixir/mix.exs elixir/mix.lock ./
RUN mix deps.get --only $MIX_ENV

COPY elixir/config/$MIX_ENV.exs config/$MIX_ENV.exs
COPY elixir/config/config.exs config/config.exs
RUN mix deps.compile

COPY elixir/assets/package.json elixir/assets/package-lock.json ./assets/
RUN npm config set registry https://registry.npmmirror.com && \
    npm ci --prefix ./assets --progress=false --no-audit --loglevel=error

COPY elixir/assets assets
COPY elixir/priv/static priv/static
RUN mix assets.deploy

COPY elixir/lib lib
COPY elixir/priv/repo/migrations priv/repo/migrations
COPY elixir/priv/gettext priv/gettext
COPY grafana/dashboards ../grafana/dashboards
COPY VERSION ../VERSION
COPY NOTICE LICENSE ../
RUN mix compile

COPY elixir/config/runtime.exs config/runtime.exs
RUN mix release --path /opt/built

# Read-only here: --chmod on the final COPY would also apply to the directory
# it creates and lock out the runtime user.
COPY --chmod=444 NOTICE LICENSE /opt/legal/

########################################################################

FROM debian:trixie-slim AS app

ENV LANG=C.UTF-8 \
    SRTM_CACHE=/opt/app/.srtm_cache \
    HOME=/opt/app

WORKDIR $HOME

RUN echo "Types: deb" > /etc/apt/sources.list.d/debian.sources && \
    echo "URIs: http://mirrors.ustc.edu.cn/debian" >> /etc/apt/sources.list.d/debian.sources && \
    echo "Suites: trixie trixie-updates" >> /etc/apt/sources.list.d/debian.sources && \
    echo "Components: main" >> /etc/apt/sources.list.d/debian.sources && \
    echo "Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg" >> /etc/apt/sources.list.d/debian.sources && \
    echo "" >> /etc/apt/sources.list.d/debian.sources && \
    echo "Types: deb" >> /etc/apt/sources.list.d/debian.sources && \
    echo "URIs: http://mirrors.ustc.edu.cn/debian-security" >> /etc/apt/sources.list.d/debian.sources && \
    echo "Suites: trixie-security" >> /etc/apt/sources.list.d/debian.sources && \
    echo "Components: main" >> /etc/apt/sources.list.d/debian.sources && \
    echo "Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg" >> /etc/apt/sources.list.d/debian.sources && \
    rm -f /etc/apt/sources.list && \
    apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates \
        libodbc2 \
        libsctp1 \
        libssl3t64 \
        libstdc++6 \
        tini \
        tzdata \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd --gid 10001 --system nonroot \
    && useradd  --uid 10000 --system --gid nonroot --home-dir /home/nonroot --shell /sbin/nologin nonroot \
    && chown -R nonroot:nonroot .

COPY --from=builder /opt/legal/ /usr/share/doc/teslamate/

COPY entrypoint.sh /
RUN sed -i 's/\r$//' /entrypoint.sh && \
    chmod 555 /entrypoint.sh && \
    chown nonroot:nonroot /entrypoint.sh

USER nonroot:nonroot
COPY --from=builder --chown=nonroot:nonroot --chmod=555 /opt/built .
RUN mkdir $SRTM_CACHE

EXPOSE 4000

ENTRYPOINT ["tini", "--", "/bin/dash", "/entrypoint.sh"]
CMD ["bin/teslamate", "start"]
