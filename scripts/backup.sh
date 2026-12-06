#!/usr/bin/env bash
# Downloads a consistent copy of the live database from Fly.io.
#
#   scripts/backup.sh <app-name> [output-folder]
#
# Uses SQLite's online backup on the server, so it's safe while teachers are using
# the app. The copy lands in ./backups/ by default, which git ignores. It holds
# children's names and password hashes: keep it somewhere the school approves of.
set -euo pipefail

app="${1:?usage: scripts/backup.sh <app-name> [output-folder]}"
out_dir="${2:-backups}"
out_file="$out_dir/starchart-$(date +%Y-%m-%d-%H%M).db"

mkdir -p "$out_dir"

echo "Making a backup on the server..."
fly ssh console -a "$app" -C "sqlite3 /data/app.db '.backup /data/backup.db'"

echo "Downloading it to $out_file..."
fly ssh sftp get -a "$app" /data/backup.db "$out_file"

echo "Removing the copy from the server..."
fly ssh console -a "$app" -C "rm /data/backup.db"

if command -v sqlite3 >/dev/null; then
  result="$(sqlite3 "$out_file" 'PRAGMA integrity_check;')"
  if [[ "$result" != "ok" ]]; then
    echo "Backup failed the integrity check: $result" >&2
    exit 1
  fi
  activities="$(sqlite3 "$out_file" 'SELECT COUNT(*) FROM activities;')"
  students="$(sqlite3 "$out_file" 'SELECT COUNT(*) FROM students;')"
  echo "Integrity check passed: $students students, $activities activities."
fi

echo "Saved $out_file"
