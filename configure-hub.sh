#!/bin/sh
# Applies the two pieces of hub configuration PocketBase keeps in its database
# rather than in the environment, so a template deploy needs no manual setup:
#
#   1. trusted proxy + request rate limits, so the login route is throttled per
#      client instead of not at all (PocketBase ships rate limiting disabled)
#   2. scheduled backups to the project's object-storage bucket
#
# Each concern has its own marker file on the volume. A step that has run once is
# never re-applied, so anything the operator later changes in the UI survives
# every redeploy.
set -u

DATA_DIR="${DATA_DIR:-/beszel_data}"
PORT="${PORT:-8090}"
BASE="http://127.0.0.1:${PORT}"

log() { echo "[configure-hub] $*"; }

# ---------------------------------------------------------------- wait for hub
i=0
until curl -fsS -o /dev/null --max-time 5 "${BASE}/api/health" 2>/dev/null; do
  i=$((i + 1))
  if [ "$i" -ge 150 ]; then
    log "hub did not answer /api/health after 5 minutes; skipping configuration"
    exit 0
  fi
  sleep 2
done
log "hub is up"

proxy_marker="${DATA_DIR}/.railway-proxy-configured"
backup_marker="${DATA_DIR}/.railway-backups-configured"

want_proxy=1
want_backups=1
if [ -f "$proxy_marker" ]; then want_proxy=0; fi
if [ -f "$backup_marker" ]; then want_backups=0; fi
if [ -z "${S3_BUCKET:-}" ] || [ -z "${S3_ACCESS_KEY_ID:-}" ] || [ -z "${S3_ENDPOINT:-}" ] || [ -z "${S3_SECRET_ACCESS_KEY:-}" ]; then
  want_backups=0
fi

if [ "$want_proxy" -eq 0 ] && [ "$want_backups" -eq 0 ]; then
  log "nothing to do"
  exit 0
fi

# ------------------------------------------------------------------- superuser
if [ -z "${USER_EMAIL:-}" ] || [ -z "${USER_PASSWORD:-}" ]; then
  log "USER_EMAIL / USER_PASSWORD unset; cannot configure settings"
  exit 0
fi

auth_body=$(jq -n --arg i "$USER_EMAIL" --arg p "$USER_PASSWORD" \
  '{identity: $i, password: $p}')

token=$(curl -fsS --max-time 15 \
  -X POST "${BASE}/api/collections/_superusers/auth-with-password" \
  -H 'Content-Type: application/json' \
  -d "$auth_body" | jq -r '.token // empty')

if [ -z "$token" ]; then
  log "superuser auth failed; leaving settings alone"
  exit 0
fi

patch_settings() {
  curl -fsS --max-time 20 -X PATCH "${BASE}/api/settings" \
    -H 'Content-Type: application/json' \
    -H "Authorization: ${token}" \
    -d "$1"
}

# --------------------------------------------------- trusted proxy + throttling
if [ "$want_proxy" -eq 1 ]; then
  # Railway's edge overwrites any client-supplied X-Forwarded-For and appends its
  # own rotating address, so the leftmost entry is the real client and needs no
  # trust list. Reading right-to-left instead would key every limiter on an
  # address that changes per request, which is the same as no limiter at all.
  body='{"trustedProxy":{"headers":["X-Forwarded-For"],"useLeftmostIP":true},"rateLimits":{"enabled":true}}'
  if out=$(patch_settings "$body"); then
    rules=$(printf '%s' "$out" | jq -r '.rateLimits.rules | length')
    log "trusted proxy set to leftmost X-Forwarded-For; rate limiting enabled (${rules} rules)"
    : > "$proxy_marker"
  else
    log "failed to apply proxy/rate-limit settings"
  fi
fi

# ----------------------------------------------------------- scheduled backups
if [ "$want_backups" -eq 1 ]; then
  cron="${BACKUP_CRON:-0 4 * * *}"
  keep="${BACKUP_KEEP:-7}"
  body=$(jq -n \
    --arg cron "$cron" \
    --argjson keep "$keep" \
    --arg bucket "${S3_BUCKET}" \
    --arg region "${S3_REGION:-auto}" \
    --arg endpoint "${S3_ENDPOINT}" \
    --arg key "${S3_ACCESS_KEY_ID}" \
    --arg secret "${S3_SECRET_ACCESS_KEY}" \
    '{backups: {cron: $cron, cronMaxKeep: $keep, s3: {
        enabled: true, bucket: $bucket, region: $region, endpoint: $endpoint,
        accessKey: $key, secret: $secret, forcePathStyle: true}}}')
  if out=$(patch_settings "$body"); then
    log "backups scheduled to bucket ${S3_BUCKET} on '${cron}', keeping ${keep}"
    : > "$backup_marker"
  else
    log "failed to apply backup settings"
  fi
fi

log "done"
