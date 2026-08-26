# beszel-railway

Deployment source for [Beszel](https://github.com/henrygd/beszel)'s hub on
[Railway](https://railway.com).

Beszel publishes its hub as a `FROM scratch` image: a single static Go binary, no
shell, nothing to hook a boot-time step onto. This repo keeps that binary byte for
byte and wraps it in the thinnest layer that lets a Railway deployment configure
itself:

| File | Does |
|---|---|
| `Dockerfile` | copies `/beszel` out of `henrygd/beszel:latest` onto Alpine with `ca-certificates`, `curl`, `jq` and `tini` |
| `entrypoint.sh` | creates the data directory, names it explicitly (PocketBase resolves its default relative to the binary), starts the hub |
| `configure-hub.sh` | applies the settings PocketBase keeps in its database rather than in the environment |
| `railway.json` | health check, restart policy, single replica |

## What `configure-hub.sh` does

Two things the hub cannot be told through environment variables, applied once each
and then never again — each guarded by its own marker file on the volume, so
anything an operator later changes in the UI survives every redeploy:

1. **Trusted proxy and request throttling.** PocketBase ships rate limiting
   disabled and with no trusted-proxy configuration. Railway's edge overwrites any
   client-supplied `X-Forwarded-For` and appends its own address, so the leftmost
   entry is the real client; the script sets exactly that and turns the default
   rules on, which is what makes the login route throttled per client rather than
   not at all.
2. **Scheduled backups to object storage.** When the `S3_*` variables are present,
   the hub's SQLite database is backed up to the bucket on `BACKUP_CRON`, keeping
   `BACKUP_KEEP` copies. Skipped entirely when they are unset.

## Variables

| Variable | Required | Notes |
|---|---|---|
| `USER_EMAIL` | yes | first superuser and first user; also what closes the anonymous first-run account creation |
| `USER_PASSWORD` | yes | read once, on the first boot only |
| `APP_URL` | yes | `https://${{RAILWAY_PUBLIC_DOMAIN}}` — used in alert links |
| `PORT` | yes | `8090` |
| `S3_BUCKET` `S3_ENDPOINT` `S3_REGION` `S3_ACCESS_KEY_ID` `S3_SECRET_ACCESS_KEY` | no | enables scheduled backups |
| `BACKUP_CRON` | no | default `0 4 * * *` |
| `BACKUP_KEEP` | no | default `7` |
| `DATA_DIR` | no | default `/beszel_data`, the volume mount |

Every other Beszel hub variable works unchanged — see
[beszel.dev/guide/environment-variables](https://beszel.dev/guide/environment-variables).
Leave `AUTO_LOGIN` and `TRUSTED_AUTH_HEADER` unset on a public deployment: both
authenticate a request from an unauthenticated input.
