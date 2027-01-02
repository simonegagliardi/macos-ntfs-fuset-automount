#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CURRENT_USER="$(whoami)"
PLIST_NAME="com.local.ntfs-automount.plist"
AGENT_DIR="$HOME/Library/LaunchAgents"
AGENT_PLIST="$AGENT_DIR/$PLIST_NAME"
SUDOERS_FILE="/etc/sudoers.d/ntfs-3g"

echo "==> Checking prerequisites..."
if ! command -v ntfs-3g >/dev/null 2>&1; then
  echo "ERROR: ntfs-3g not found in PATH (/usr/local/bin or /opt/homebrew/bin)."
  echo "Compile and install macos-fuse-t/ntfs-3g first (see README.md)."
  exit 1
fi

NTFS3G_PATH="$(command -v ntfs-3g)"
echo "Found ntfs-3g at: $NTFS3G_PATH"

# 1. Remove any legacy root LaunchDaemon from earlier setups
if [ -f "/Library/LaunchDaemons/com.local.auto-ntfs.plist" ]; then
  echo "==> Removing legacy root LaunchDaemon..."
  sudo launchctl bootout system/com.local.auto-ntfs 2>/dev/null || true
  sudo rm -f /Library/LaunchDaemons/com.local.auto-ntfs.plist /usr/local/bin/auto-ntfs.sh
fi

# 2. Install scripts into /usr/local/bin
echo "==> Installing ntfs-mount and ntfs-clean to /usr/local/bin..."
sudo mkdir -p /usr/local/bin
sudo install -m 755 "$SCRIPT_DIR/ntfs-mount.sh" /usr/local/bin/ntfs-mount
sudo install -m 755 "$SCRIPT_DIR/ntfs-clean.sh" /usr/local/bin/ntfs-clean

# 3. Configure passwordless scoped sudoers rule (validated via visudo)
echo "==> Configuring scoped sudoers rule at $SUDOERS_FILE..."
TMP_SUDOERS="$(mktemp)"
cat << SUDO_EOF > "$TMP_SUDOERS"
# Allow $CURRENT_USER to mount/unmount NTFS volumes via ntfs-3g without password prompt
$CURRENT_USER ALL=(root) NOPASSWD: $NTFS3G_PATH, /sbin/umount, /bin/mkdir, /bin/rmdir
SUDO_EOF

if sudo visudo -cf "$TMP_SUDOERS" >/dev/null 2>&1; then
  sudo install -m 440 -o root -g wheel "$TMP_SUDOERS" "$SUDOERS_FILE"
  rm -f "$TMP_SUDOERS"
else
  rm -f "$TMP_SUDOERS"
  echo "ERROR: Generated sudoers rule failed visudo syntax validation. Aborting."
  exit 1
fi

# 4. Install and load user-session LaunchAgent
echo "==> Installing LaunchAgent at $AGENT_PLIST..."
mkdir -p "$AGENT_DIR"
launchctl bootout "gui/$(id -u)/com.local.ntfs-automount" 2>/dev/null || true

cat << PLIST_EOF > "$AGENT_PLIST"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://apple.com">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.local.ntfs-automount</string>
  <key>ProgramArguments</key>
  <array>
    <string>/usr/local/bin/ntfs-mount</string>
  </array>
  <key>WatchPaths</key>
  <array>
    <string>/Volumes</string>
  </array>
  <key>ThrottleInterval</key>
  <integer>5</integer>
  <key>StandardOutPath</key>
  <string>$HOME/Library/Logs/ntfs-automount.log</string>
  <key>StandardErrorPath</key>
  <string>$HOME/Library/Logs/ntfs-automount.log</string>
</dict>
</plist>
PLIST_EOF

chmod 644 "$AGENT_PLIST"
launchctl bootstrap "gui/$(id -u)" "$AGENT_PLIST"

echo "==> Done! NTFS drives will now auto-mount read/write on plug-in."
echo "    Commands available: 'ntfs-mount' and 'ntfs-clean' (or 'ntfs-clean --recover')"
