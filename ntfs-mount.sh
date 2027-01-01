#!/bin/bash
set -euo pipefail

export PATH="/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"

NTFS3G_BIN="$(command -v ntfs-3g || true)"
LOG_FILE="/tmp/ntfs-automount.log"
LOCK_DIR="/tmp/ntfs-automount.lock"

log() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG_FILE"
}

# Prevent concurrent runs
if ! mkdir "$LOCK_DIR" 2>/dev/null; then
  exit 0
fi
trap 'rmdir "$LOCK_DIR" 2>/dev/null || true' EXIT

if [ -z "$NTFS3G_BIN" ]; then
  log "ERROR: ntfs-3g binary not found in PATH."
  exit 1
fi

# Resolve active GUI console user & group dynamically
CONSOLE_UID=$(stat -f "%u" /dev/console 2>/dev/null || id -u)
CONSOLE_GID=$(stat -f "%g" /dev/console 2>/dev/null || id -g)

# Wait briefly for macOS DiskArbitration/FSKit to finish initial read-only mount
sleep 2

for attempt in {1..8}; do
  found=0
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    found=1

    dev=$(echo "$line" | awk '{print $1}')
    current_mp=$(echo "$line" | sed -E 's|^/dev/[^ ]+ on (.*) \(ntfs,.*|\1|')

    # Fetch true NTFS volume label (avoids "Elements 1" suffix from stale mountpoints)
    label=$(diskutil info "$dev" 2>/dev/null | awk -F': *' '/Volume Name/ {print $2}')
    [ -z "$label" ] && label="NTFS_$(basename "$dev")"
    target_mp="/Volumes/$label"

    log "Detected read-only NTFS volume: $dev at '$current_mp' (label: '$label')"

    # Unmount macOS read-only FSKit/kext mount
    if ! diskutil unmount "$dev" >/dev/null 2>&1; then
      sudo -n umount "$current_mp" >/dev/null 2>&1 || umount "$current_mp" >/dev/null 2>&1 || true
    fi

    # Clean up stale empty mount directory if left behind
    if [ -d "$target_mp" ] && [ -z "$(ls -A "$target_mp" 2>/dev/null)" ]; then
      sudo -n rmdir "$target_mp" 2>/dev/null || rmdir "$target_mp" 2>/dev/null || true
    fi

    sudo -n mkdir -p "$target_mp"
    if sudo -n "$NTFS3G_BIN" "$dev" "$target_mp" \
      -o local \
      -o allow_other \
      -o uid="$CONSOLE_UID" \
      -o gid="$CONSOLE_GID" \
      -o volname="$label" >> "$LOG_FILE" 2>&1; then
      log "SUCCESS: Mounted $dev read/write at '$target_mp' (uid=$CONSOLE_UID, gid=$CONSOLE_GID)"
    else
      log "ERROR: Failed to mount $dev at '$target_mp'"
    fi
  done < <(mount | grep -E "^/dev/disk[0-9]+s[0-9]+ on .* \(ntfs,.*read-only" || true)

  [ "$found" -eq 1 ] && break
  sleep 1
done
