# syntax=docker/dockerfile:1
#
# Production image for running login-server + char-server + map-server
# (Renewal mode) in a single container, targeting Railway deployment.
#
# Build-time option:
#   PACKETVER  - client packet version the servers are compiled for.
#                Defaults to a recent (2023+) client. Override with
#                `docker build --build-arg PACKETVER=YYYYMMDD .`
#
# This does NOT build web-server (not needed to get login/char/map online;
# add a 4th stage copy + entrypoint line later if you want it).

##############################################
# Stage 1: build
##############################################
FROM debian:bookworm-slim AS builder

RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential \
        cmake \
        git \
        ca-certificates \
        zlib1g-dev \
        libpcre3-dev \
        default-libmysqlclient-dev \
        pkg-config \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /src
COPY . .

ARG PACKETVER=20230706

# Renewal is the CMake default (no ENABLE_PRERE flag passed).
# Binaries land at the source root (CMAKE_RUNTIME_OUTPUT_DIRECTORY),
# i.e. /src/login-server, /src/char-server, /src/map-server.
RUN cmake -B build -DCMAKE_BUILD_TYPE=Release -DPACKETVER=${PACKETVER} -DENABLE_WEB_SERVER=OFF \
    && cmake --build build -j"$(nproc)"

##############################################
# Stage 2: runtime
##############################################
FROM debian:bookworm-slim AS runtime

RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates \
        zlib1g \
        libpcre3 \
        default-libmysqlclient-dev \
        bash \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /rathena

COPY --from=builder /src/login-server /src/char-server /src/map-server ./
COPY conf ./conf
COPY db ./db
COPY npc ./npc

RUN mkdir -p log \
    && cp -r conf/import-tmpl conf/import \
    && cp -r conf/msg_conf/import-tmpl conf/msg_conf/import \
    && cp -r db/import-tmpl db/import

COPY docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
RUN chmod +x /usr/local/bin/docker-entrypoint.sh

ENTRYPOINT ["/usr/local/bin/docker-entrypoint.sh"]
