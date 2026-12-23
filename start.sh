#!/bin/sh
# Neutral-named components: core / edge / refresh.
# Secrets arrive via environment (APP_UUID, FEED_TOKEN); nothing secret is baked into the image.
set -eu
: "${APP_UUID:?APP_UUID env var is required}"
: "${FEED_TOKEN:?FEED_TOKEN env var is required}"
PORT="${PORT:-8080}"
FEED_COUNTRIES="${FEED_COUNTRIES:-JP,KR,US,CA,VN,TH,MX,AR,AE,HU,UA,RU}"
export FIRST_REFRESH_DELAY="${FIRST_REFRESH_DELAY:-5}"
export REFRESH_SECONDS="${REFRESH_SECONDS:-2700}"
export MAX_PER_COUNTRY="${MAX_PER_COUNTRY:-3}"
export SEED_DIR=/etc/app
export LIST_DIR=/tmp/lists

mkdir -p /tmp/lists /etc/app/feed
# Empty provider placeholders for every enabled country; refresh fills them
# from the public volunteer gateway list shortly after boot.
for cc in $(cat /etc/app/countries.txt); do
  lower=$(printf '%s' "$cc" | tr 'A-Z' 'a-z')
  [ -f "/tmp/lists/$lower.yaml" ] || printf 'proxies: []\n' > "/tmp/lists/$lower.yaml"
done

sed "s/<YOUR_UUID>/$APP_UUID/g" /etc/app/core.yaml > /tmp/core.yaml
sed -e "s/<YOUR_FEED_TOKEN>/$FEED_TOKEN/g" -e "s/__PORT_LINE__/:$PORT/" /etc/app/edge.conf.tmpl > /tmp/edge.conf

HOST="${RENDER_EXTERNAL_HOSTNAME:-}"
if [ -z "$HOST" ] && [ -n "${RENDER_EXTERNAL_URL:-}" ]; then
  HOST=$(printf '%s' "$RENDER_EXTERNAL_URL" | sed -e 's|^https\?://||' -e 's|/.*$||')
fi
if [ -z "$HOST" ]; then
  HOST="${PUBLIC_HOST:-localhost}"
  echo "warning: no public hostname known yet, feed links will use $HOST" >&2
fi
python3 /etc/app/make_feed.py --domain "$HOST" --uuid "$APP_UUID" \
  --countries "$FEED_COUNTRIES" --out /etc/app/feed/list.txt

GOMEMLIMIT=280MiB /usr/local/bin/core -d /tmp -f /tmp/core.yaml &
GOMEMLIMIT=48MiB /usr/local/bin/refresh &
exec env GOMEMLIMIT=64MiB /usr/local/bin/edge run --config /tmp/edge.conf --adapter caddyfile
