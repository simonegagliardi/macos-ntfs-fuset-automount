#!/bin/bash
set -euo pipefail

AGENT_PLIST="$HOME/Library/LaunchAgents/com.local.ntfs-automount.plist"
SUDOERS_FILE="/etc/sudoers.d/ntfs-3g"

echo "==> Unloading LaunchAgent..."
launchctl bootout "gui/$(id -u)/com.local.ntfs-automount" 2>/dev/null || true
rm -f "$AGENT_PLIST"

echo "==> Removing installed scripts and sudoers rule..."
sudo rm -f /usr/local/bin/ntfs-mount /usr/local/bin/ntfs-clean "$SUDOERS_FILE" /tmp/ntfs-automount.log

echo "==> Uninstall complete. (Your compiled /usr/local/bin/ntfs-3g binary was kept intact.)"

