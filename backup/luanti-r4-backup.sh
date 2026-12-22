#!/bin/bash
# Public, parameterized version of the R4 backup workflow.
set -Eeuo pipefail
export PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin
umask 077

: "${BACKUP_BUCKET:?Set BACKUP_BUCKET to the private backup bucket name}"
[[ "$BACKUP_BUCKET" =~ ^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$ ]] || { echo 'Invalid backup bucket name' >&2; exit 1; }
REGION="${AWS_REGION:-ap-southeast-2}"
CONTAINER=luanti
SOURCE=/data/luanti
RESTART_NEEDED=0

exec 9>/run/lock/luanti-backup.lock
flock -n 9 || { echo 'Backup already running' >&2; exit 1; }
mountpoint -q /data
test -f "$SOURCE/worlds/world/world.mt"
test "$(docker inspect -f '{{.State.Running}}' "$CONTAINER")" = true
WORKDIR=$(mktemp -d /var/tmp/luanti-backup.XXXXXX)
TIMESTAMP=$(TZ=Asia/Taipei date +%Y%m%d-%H%M%S)
ARCHIVE="$WORKDIR/world-$TIMESTAMP.tar.gz"

cleanup() {
    rc=$?
    if [ "$RESTART_NEEDED" -eq 1 ]; then
        echo 'Attempting to recover Luanti service...' >&2
        docker start "$CONTAINER" || { echo 'ERROR: Restart failed' >&2; rc=1; }
    fi
    if [ "$rc" -ne 0 ]; then
        echo "Backup failed; inspect local temporary directory: $WORKDIR" >&2
    fi
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

echo "[$(date -Is)] Backup started"
RESTART_NEEDED=1
docker stop -t 60 "$CONTAINER"
test "$(docker inspect -f '{{.State.ExitCode}}' "$CONTAINER")" = 0
tar -czf "$ARCHIVE" -C /data luanti
docker start "$CONTAINER"
test "$(docker inspect -f '{{.State.Running}}' "$CONTAINER")" = true
RESTART_NEEDED=0
gzip -t "$ARCHIVE"
aws s3 cp "$ARCHIVE" "s3://$BACKUP_BUCKET/backups/worlds/" --region "$REGION"
rm -f -- "$ARCHIVE"
rmdir -- "$WORKDIR"
echo "[$(date -Is)] Backup completed successfully"
