#!/bin/bash
set -euo pipefail

export PATH="/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"

NTFS3G_BIN="$(command -v ntfs-3g || true)"
LOG_DIR="$HOME/Library/Logs"
LOG_FILE="$LOG_DIR/ntfs-automount.log"
mkdir -p "$LOG_DIR"
# FUSE-T backend: "smb" (fast, recommended) or "nfs" (fallback).
# Override at runtime with: NTFS_FUSE_BACKEND=nfs
FUSE_BACKEND="${NTFS_FUSE_BACKEND:-smb}"
LOCK_DIR="/tmp/ntfs-automount.lock"

log() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG_FILE"
}

if ! mkdir "$LOCK_DIR" 2>/dev/null; then
  exit 0
fi
trap 'rmdir "$LOCK_DIR" 2>/dev/null || true' EXIT

if [ -z "$NTFS3G_BIN" ]; then
  log "ERROR: ntfs-3g binary not found in PATH."
  exit 1
fi

CONSOLE_UID=$(stat -f "%u" /dev/console 2>/dev/null || id -u)
CONSOLE_GID=$(stat -f "%g" /dev/console 2>/dev/null || id -g)

# Wait briefly for macOS FSKit to settle initial read-only mount
sleep 2

while IFS= read -r line; do
  [ -z "$line" ] && continue

  dev=$(echo "$line" | awk '{print $1}')
  current_mp=$(echo "$line" | sed -E 's|^/dev/[^ ]+ on (.*) \(ntfs,.*|\1|')

  label=$(diskutil info "$dev" 2>/dev/null | awk -F': *' '/Volume Name/ {print $2}')
  [ -z "$label" ] && label="NTFS_$(basename "$dev")"
  target_mp="/Volumes/$label"

  log "Detected read-only NTFS mount: $dev at '$current_mp' (label: '$label')"

  # Prompt user via native macOS dialog (auto-defaults to Read-Only after 30s)
  choice=$(osascript -e "button returned of (display dialog \"NTFS drive '$label' ($dev) is mounted Read-Only.\n\nWould you like to remount it Read/Write using NTFS-3G?\" buttons {\"Keep Read-Only\", \"Mount Read/Write\"} default button \"Mount Read/Write\" with title \"NTFS-3G Automount\" with icon caution giving up after 30)" 2>/dev/null || echo "Keep Read-Only")

  if [ "$choice" != "Mount Read/Write" ]; then
    log "User chose '$choice' for '$label'. Leaving native read-only mount active."
    continue
  fi

  if ! diskutil unmount "$dev" >/dev/null 2>&1; then
    sudo -n umount "$current_mp" >/dev/null 2>&1 || true
  fi

  if [ -d "$target_mp" ] && [ -z "$(ls -A "$target_mp" 2>/dev/null)" ]; then
    sudo -n rmdir "$target_mp" 2>/dev/null || true
  fi

  sudo -n mkdir -p "$target_mp"
  if sudo -n "$NTFS3G_BIN" "$dev" "$target_mp" \
    -o local \
    -o allow_other \
    -o uid="$CONSOLE_UID" \
    -o gid="$CONSOLE_GID" \
    -o "volname=$label" \
    -o "backend=$FUSE_BACKEND" \
    -o noatime \
    -o async >> "$LOG_FILE" 2>&1; then
    log "SUCCESS: Mounted $dev read/write at '$target_mp' (uid=$CONSOLE_UID, gid=$CONSOLE_GID)"
    osascript -e "display notification \"'$label' is now mounted Read/Write.\" with title \"NTFS-3G Automount\"" 2>/dev/null || true
  else
    log "ERROR: Failed to mount $dev at '$target_mp'"
    osascript -e "display dialog \"Failed to remount '$label' Read/Write. Check ~/Library/Logs/ntfs-automount.log.\" buttons {\"OK\"} default button \"OK\" with icon stop" 2>/dev/null || true
  fi
done < <(mount | grep -E "^/dev/disk[0-9]+s[0-9]+ on .* \(ntfs,.*read-only" || true)
