# Deploying to Fly.io

How to run the server on [Fly.io](https://fly.io). Fly handles HTTPS and WebSockets, so there's no VPS, Caddy or systemd to manage. For a VPS instead, see [deployment.md](deployment.md).

> **Never commit secrets.** `JWT_SECRET` and `ADMIN_PASSWORD` are set with `fly secrets set`, never in `fly.toml`.

## Overview

```
Internet
   │  443 (HTTPS and WebSocket)
   ▼
Fly's proxy: HTTPS certificate, sets Fly-Client-IP
   │  0.0.0.0:8080
   ▼
star_chart_server: one machine in London (lhr)
   │
   ▼
/data/app.db on a Fly volume (snapshotted daily)
```

The repo has everything Fly needs:

| File | What it does |
| --- | --- |
| `Dockerfile` | Builds the server only, and runs it from `/data` |
| `.dockerignore` | Keeps `target/`, `node_modules/`, local databases and `.env` files out of the build |
| `fly.example.toml` | A template for `fly.toml`: the region, volume, settings, and one always-on machine. Your own `fly.toml` holds your app name, and git ignores it. |

`fly.toml` sets these for the server:

| Variable | Value | Why |
| --- | --- | --- |
| `BIND_ADDR` | `0.0.0.0:8080` | Fly's proxy can't reach the default, `127.0.0.1:3000` |
| `TRUST_FLY_CLIENT_IP` | `true` | The rate limits read the client's address from `Fly-Client-IP`. Without it, every user would share one limit. **Only set this on Fly**: anywhere else, clients could fake the header. |
| `LOG_TO_STDOUT` | `true` | Logs go to `fly logs` instead of files |

**Run exactly one machine.** SQLite lives on one machine's volume, and live updates are only sent to teachers connected to the same machine.

## First deploy

1. **Install the CLI and log in.** Fly asks for a card before you can create machines.
   ```sh
   brew install flyctl
   fly auth signup        # or: fly auth login
   ```
2. **Name the app.** Copy the template with `cp fly.example.toml fly.toml`. In `fly.toml`, change `app = "starchart-change-me"` to a name nobody else on Fly has, e.g. `starchart-yourschool`. Use only lowercase letters, numbers and dashes. The server will be at `https://starchart-yourschool.fly.dev`.
3. **Create the app.** Run this from the repo root:
   ```sh
   fly apps create starchart-yourschool
   ```
   Don't use `fly launch`: it rewrites `fly.toml` and creates two machines.
4. **Create the volume.** This is the disk that survives deploys. Fly warns that one volume has no redundancy; that's expected, so answer yes.
   ```sh
   fly volumes create starchart_data --region lhr --size 1
   ```
5. **Set the secrets.** First make an admin password with `openssl rand -base64 24` and save it in a password manager: it's needed to create teacher accounts, and Fly secrets can't be read back. Then:
   ```sh
   fly secrets set JWT_SECRET="$(openssl rand -base64 48)" ADMIN_PASSWORD='<the admin password>'
   ```
   `JWT_SECRET` must be at least 32 characters. You never need to see it.
6. **Deploy.** The build runs on Fly's builders, not your computer. The first one takes a few minutes, because the release profile uses LTO.
   ```sh
   fly deploy
   ```
7. **Check it.**
   ```sh
   fly status                                          # exactly 1 machine, "started"
   fly logs                                            # "Listening on 0.0.0.0:8080"
   curl -i https://starchart-yourschool.fly.dev/login  # 405 Method Not Allowed means it's reachable
   ```
   If `fly status` shows more than one machine, run `fly scale count 1`.
8. **Create the first teacher.** The leading space keeps the command out of your shell history in bash, and in zsh after `setopt HIST_IGNORE_SPACE`:
   ```sh
    curl -i -X POST https://starchart-yourschool.fly.dev/create_login \
      -H 'Content-Type: application/json' \
      -d '{"username":"teacher1","password":"<at least 8 characters>","admin_code":"<ADMIN_PASSWORD>"}'
   ```
   Expect `201 Created`.
9. **Build the desktop app with the address built in.** Run this from `starChartFrontend/`:
   ```sh
   STAR_CHART_SERVER=https://starchart-yourschool.fly.dev npm run tauri build
   ```
   The address is compiled into the app, so teachers don't need to set anything. Setting `STAR_CHART_SERVER` when the app starts still overrides it, for testing.

## Day to day

| Task | Command |
| --- | --- |
| Deploy an update | `fly deploy` |
| Live logs | `fly logs` |
| Is it running? | `fly status` |
| Shell on the server | `fly ssh console` |
| Restart | `fly apps restart starchart-yourschool` |
| List secret names | `fly secrets list` |
| Stop, keeping the data | `fly scale count 0` (start again with `fly scale count 1`) |

**Updates.** `fly deploy` restarts the only machine, so the server is down for a few seconds to a minute, and open connections drop. Deploy outside lesson time. New migrations run when the server starts, so take a backup first if the update changes the database.

**Changing secrets.** `fly secrets set ...` restarts the server. Changing `JWT_SECRET` logs every teacher out, which is useful if a token may have leaked.

**Cost.** One small machine and a 1 GB volume. Check **Billing** in `fly dashboard` after the first month: Fly has no hard spending cap.

**Your own domain (optional).** `fly certs add stars.yourschool.uk`, then add the DNS record Fly shows you. Rebuild the app with the new address.

## Backups

The database holds children's names and teachers' password hashes. Keep backups somewhere the school approves of.

- **Automatic:** Fly snapshots the volume daily and keeps the snapshots for a few days. `fly volumes list` shows the volume id, and `fly volumes snapshots list <volume id>` lists the snapshots.
- **Check the automatic snapshots are on.** `fly volumes list` should show scheduled snapshots enabled. To keep them for two weeks instead of the default five days:
  ```sh
  fly volumes update <volume id> --scheduled-snapshots=true --snapshot-retention 14
  ```
- **Your own copy (weekly or so).** Run this from the repo root. It makes a consistent copy on the server, downloads it to `backups/` (which git ignores) and checks it opens:
  ```sh
  scripts/backup.sh starchart-yourschool
  ```
  Don't copy `app.db` directly while the server is running: recent changes may still be in `app.db-wal`. The script does the same as these manual steps:
  ```sh
  fly ssh console
  # on the server:
  sqlite3 /data/app.db ".backup /data/backup.db"
  exit
  # back on your computer:
  fly ssh sftp get /data/backup.db ./starchart-backup-$(date +%F).db
  ```
- **Restoring from a snapshot:** create a new volume from it (`fly volumes create starchart_data --snapshot-id <snapshot id> --region lhr`), destroy the old volume, and deploy again.
- **Restoring from your own copy.** Upload it, copy it into the live database with SQLite's online restore (safe while the server is running), then restart so every teacher reloads:
  ```sh
  fly ssh sftp shell
  # in the sftp prompt:
  put ./starchart-backup-2026-12-05.db /data/restore.db
  # Ctrl-D to leave, then:
  fly ssh console
  # on the server:
  sqlite3 /data/app.db ".restore /data/restore.db"
  rm /data/restore.db
  exit
  # back on your computer:
  fly apps restart starchart-yourschool
  ```
  Anything recorded after the backup was taken is lost. Practise this once before you need it.

## Shutting down for good

```sh
fly apps destroy starchart-yourschool
```

This deletes everything, **including the volume and its snapshots**. Take a backup first.
