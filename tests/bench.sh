#!/bin/sh
# No Docker, network listeners, credentials or persistent data.
set -eu
pgbin=${PGBIN:-/opt/homebrew/opt/postgresql@16/bin}
packages=${XDG_DATA_HOME:-$HOME/.local/share}/${NVIM_APPNAME:-nvim}/site/pack/dit/opt
tmp=$(mktemp -d /private/tmp/dit-bench-XXXXXXXX)
started=no
cleanup() {
  if [ "$started" = yes ]; then "$pgbin/pg_ctl" -D "$tmp/data" -m fast -w stop >/dev/null || return; fi
  rm -rf -- "$tmp"
}
trap cleanup EXIT
trap 'exit 1' INT TERM
export LC_ALL=C
export HOME="$tmp"
export XDG_DATA_HOME="$tmp/share" XDG_STATE_HOME="$tmp/state" XDG_CONFIG_HOME="$tmp/config" XDG_CACHE_HOME="$tmp/cache"
"$pgbin/initdb" -D "$tmp/data" -A trust -U fixture -E UTF8 >/dev/null
"$pgbin/pg_ctl" -D "$tmp/data" -l "$tmp/log" -w -o "-k $tmp -c listen_addresses='' -c unix_socket_permissions=0700" start >/dev/null
started=yes
"$pgbin/psql" -X -w -h "$tmp" -U fixture -d postgres -v ON_ERROR_STOP=1 -c 'CREATE DATABASE catalog' >/dev/null
"$pgbin/psql" -X -w -h "$tmp" -U fixture -d catalog -v ON_ERROR_STOP=1 -f examples/book-catalog/seed.sql >/dev/null
sql="SELECT json_agg(json_build_array(n.nspname,c.relname,a.attnum,a.attname,format_type(a.atttypid,a.atttypmod),CASE WHEN a.attnotnull THEN 'NO' ELSE 'YES' END) ORDER BY a.attnum) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace JOIN pg_attribute a ON a.attrelid=c.oid WHERE n.nspname='public' AND c.relkind='r' AND a.attnum>0 AND NOT a.attisdropped"
NVIM_LOG_FILE=/dev/null nvim --headless -u NONE -i NONE -l tests/bench.lua "$tmp" "$pgbin/psql" "$sql" "$packages"
