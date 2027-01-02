#!/bin/bash
set -euo pipefail

export PATH="/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"

LOG_DIR="$HOME/Library/Logs"
LOG_FILE="$LOG_DIR/ntfs-automount.log"
mkdir -p "$LOG_DIR"

log() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOG_FILE"
}

RECOVER_MODE=false
TARGET_VOL=""

for arg in "$@"; do
  case "$arg" in
    --recover|-r)
      RECOVER_MODE=true
      ;;
    /Volumes/*)
      TARGET_VOL="$arg"
      ;;
    *)
      TARGET_VOL="/Volumes/$arg"
      ;;
  esac
done

unmount_volume() {
  local mp="$1"
  if mount | grep -q " on ${mp} "; then
    log "Unmounting '$mp'..."
    if ! sudo umount "$mp" 2>/dev/null; then
      log "Normal umount busy; forcing unmount on '$mp'..."
      sudo umount -f "$mp"
    fi
  fi

  # Remove empty leftover mount directory so macOS doesn't append " 1" on next plug-in
  if [ -d "$mp" ] && [ -z "$(ls -A "$mp" 2>/dev/null)" ]; then
    sudo rmdir "$mp" 2>/dev/null || true
    log "Cleaned up empty mountpoint '$mp'."
  sudo pkill -TERM -f "ntfs-3g.*${mp}" 2>/dev/null || true
  fi
}

if [ -n "$TARGET_VOL" ]; then
  unmount_volume "$TARGET_VOL"
else
  # Auto-detect all FUSE-T / NTFS-3G mounts in /Volumes
  found=0
  while IFS= read -r mp; do
    [ -z "$mp" ] && continue
    found=1
    unmount_volume "$mp"
  done < <(mount | awk '/fuse-t|ntfs-3g/ {for(i=1;i<=NF;i++) if($i=="on") print $(i+1)}')

  if [ "$found" -eq 0 ] && [ "$RECOVER_MODE" = false ]; then
    log "No active FUSE-T NTFS volumes found."
  fi
fi

if [ "$RECOVER_MODE" = true ]; then
  log "Running recovery: resetting orphaned ntfs-3g/go-nfsv4 processes and diskarbitrationd..."
  sudo pkill -f "ntfs-3g|go-nfsv4" 2>/dev/null || true

  # Clean any orphaned empty mount directories matching external NTFS labels
  for dev in $(diskutil list external physical 2>/dev/null | awk '/Windows_NTFS|Microsoft Basic Data/ {print $NF}'); do
    label=$(diskutil info "/dev/$dev" 2>/dev/null | awk -F': *' '/Volume Name/ {print $2}')
    if [ -n "$label" ] && [ -d "/Volumes/$label" ] && ! mount | grep -q " on /Volumes/${label} "; then
      if [ -z "$(ls -A "/Volumes/$label" 2>/dev/null)" ]; then
        sudo rmdir "/Volumes/$label" 2>/dev/null || true
        log "Removed orphaned mountpoint '/Volumes/$label'."
      fi
    fi
  done

  sudo killall -HUP diskarbitrationd 2>/dev/null || true
  log "Recovery complete. Safe to replug USB drive."
else
  log "Safe to unplug USB cable now (skipped diskutil eject to keep USB-SATA bridge awake)."
fi
