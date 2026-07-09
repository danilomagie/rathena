#!/usr/bin/env bash
#
# Renders conf/import/* from environment variables (rAthena's config
# parser does NOT support ${ENV} substitution - src/char/inter.cpp reads
# "key: value" verbatim - so values must be baked in at container start),
# then launches login-server + char-server + map-server in the foreground.
#
# Required env vars:
#   DB_HOST DB_PORT DB_USER DB_PASS DB_NAME   - MySQL/MariaDB connection
#   PUBLIC_HOST                               - public host/domain clients connect to
#   CHAR_PORT MAP_PORT                        - external TCP proxy ports (must match
#                                                the *_conf.txt listen ports below)
#
# Optional env vars (sane defaults):
#   LOGIN_PORT   (6900)   - login server listen port
#   INTER_USER   (s1)     - inter-server (char<->login, map<->char) auth user
#   INTER_PASS   (p1)     - inter-server auth password - CHANGE THIS in production
#   LOG_DB_NAME  (same as DB_NAME) - schema for logs.sql tables

set -euo pipefail

required_vars=(DB_HOST DB_PORT DB_USER DB_PASS DB_NAME PUBLIC_HOST CHAR_PORT MAP_PORT)
missing=()
for var in "${required_vars[@]}"; do
    if [ -z "${!var:-}" ]; then
        missing+=("$var")
    fi
done
if [ "${#missing[@]}" -gt 0 ]; then
    echo "docker-entrypoint: missing required env vars: ${missing[*]}" >&2
    exit 1
fi

LOGIN_PORT="${LOGIN_PORT:-6900}"
INTER_USER="${INTER_USER:-s1}"
INTER_PASS="${INTER_PASS:-p1}"
LOG_DB_NAME="${LOG_DB_NAME:-$DB_NAME}"

mkdir -p conf/import

# --- inter_conf.txt: DB connection for every server (login/char/map/web/ipban/log) ---
cat > conf/import/inter_conf.txt <<EOF
login_server_ip: ${DB_HOST}
login_server_port: ${DB_PORT}
login_server_id: ${DB_USER}
login_server_pw: ${DB_PASS}
login_server_db: ${DB_NAME}

ipban_db_ip: ${DB_HOST}
ipban_db_port: ${DB_PORT}
ipban_db_id: ${DB_USER}
ipban_db_pw: ${DB_PASS}
ipban_db_db: ${DB_NAME}

char_server_ip: ${DB_HOST}
char_server_port: ${DB_PORT}
char_server_id: ${DB_USER}
char_server_pw: ${DB_PASS}
char_server_db: ${DB_NAME}

map_server_ip: ${DB_HOST}
map_server_port: ${DB_PORT}
map_server_id: ${DB_USER}
map_server_pw: ${DB_PASS}
map_server_db: ${DB_NAME}

web_server_ip: ${DB_HOST}
web_server_port: ${DB_PORT}
web_server_id: ${DB_USER}
web_server_pw: ${DB_PASS}
web_server_db: ${DB_NAME}

log_db_ip: ${DB_HOST}
log_db_port: ${DB_PORT}
log_db_id: ${DB_USER}
log_db_pw: ${DB_PASS}
log_db_db: ${LOG_DB_NAME}
EOF

# --- login_conf.txt ---
cat > conf/import/login_conf.txt <<EOF
login_port: ${LOGIN_PORT}
EOF

# --- char_conf.txt ---
# login_ip/login_port: how THIS process reaches the login server (same container -> 127.0.0.1)
# char_ip/char_port: PUBLIC address advertised to game clients (must match the
#   Railway TCP proxy's external port for char-server; see plan doc for the
#   "match target port to external port" step).
cat > conf/import/char_conf.txt <<EOF
userid: ${INTER_USER}
passwd: ${INTER_PASS}
login_ip: 127.0.0.1
login_port: ${LOGIN_PORT}
char_ip: ${PUBLIC_HOST}
char_port: ${CHAR_PORT}
EOF

# --- map_conf.txt ---
# char_ip/char_port: how THIS process reaches the char server (same container -> 127.0.0.1)
# map_ip/map_port: PUBLIC address advertised to game clients.
cat > conf/import/map_conf.txt <<EOF
userid: ${INTER_USER}
passwd: ${INTER_PASS}
char_ip: 127.0.0.1
char_port: ${CHAR_PORT}
map_ip: ${PUBLIC_HOST}
map_port: ${MAP_PORT}
EOF

echo "docker-entrypoint: config rendered, starting login/char/map servers..."

pids=()
cleanup() {
    echo "docker-entrypoint: shutting down..."
    kill "${pids[@]}" 2>/dev/null || true
}
trap cleanup TERM INT

./login-server &
pids+=("$!")
./char-server &
pids+=("$!")
./map-server &
pids+=("$!")

# Exit (non-zero, triggering Railway's restart policy) as soon as ANY of the
# three servers dies, instead of masking a crash by waiting on all of them.
wait -n "${pids[@]}"
exit_code=$?
echo "docker-entrypoint: one of the servers exited (code ${exit_code}), stopping the rest"
cleanup
exit "${exit_code}"
