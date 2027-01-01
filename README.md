# macOS NTFS-3G + FUSE-T Automount

100% open-source, kernel-extension-free read/write NTFS support on modern macOS (Ventura, Sonoma, Sequoia, Tahoe) using **`ntfs-3g`** compiled against **`FUSE-T`**, paired with a lightweight user-session **`LaunchAgent`** (`WatchPaths` on `/Volumes`) and safe USB-bridge unmount utilities.

- **No System Integrity Protection (SIP) changes**
- **No Apple Silicon Startup Security Policy downgrades** (keeps Full Security intact)
- **No proprietary menu-bar wrappers**
- **Safe USB-SATA bridge teardown** (avoids `diskutil eject` hardware sleep traps on WD/Seagate external enclosures)

---

### Known Behavior & Tips

* **Brief Read-Only Flash on Plug-In (~2s):** Because this tool triggers via `launchd` `WatchPaths` on `/Volumes`, macOS initially mounts the drive read-only through FSKit before `ntfs-mount` automatically unmounts it and remounts it read/write via `ntfs-3g`. You will briefly see the volume appear, disappear, and reappear as read/write (`fuse-t`).
* **Ejecting in Finder:** FUSE-T exposes the mounted volume over a local NFS bridge, which Finder displays as a mounted volume/server (`fuse-t`) pointing to `/Volumes/<VolumeName>`. Click into the drive in Finder's sidebar first to make sure you are ejecting the mounted volume cleanly—or run `ntfs-clean` from Terminal for a guaranteed clean unmount and mountpoint cleanup (`ntfs-clean --recover` if a cable was yanked).

---

## 1. Prerequisites: Install FUSE-T & Build Tools

Create `/usr/local/include` first (so FUSE-T's installer links its C headers cleanly), then install `FUSE-T` and the autotools build chain via Homebrew:

```bash
sudo mkdir -p /usr/local/include
brew tap macos-fuse-t/homebrew-cask
brew install fuse-t git automake autoconf libtool libgcrypt pkg-config gnutls
```


## 2. Compile macos-fuse-t/ntfs-3g from Source

Clone the FUSE-T-patched ntfs-3g fork into ~/src and compile it with -Wl,-rpath baked into LDFLAGS (so sudo ntfs-3g always locates libfuse-t.dylib without DYLD_LIBRARY_PATH):

```bash
mkdir -p ~/src && cd ~/src
git clone https://github.com
cd ntfs-3g
./autogen.sh

CPPFLAGS="-I/usr/local/include/fuse" \
LDFLAGS="-L/usr/local/lib -Wl,-rpath,/usr/local/lib -lfuse-t" \
./configure \
  --prefix=/usr/local \
  --exec-prefix=/usr/local \
  --bindir=/usr/local/bin \
  --sbindir=/usr/local/bin \
  --with-fuse=external

make -j\$(sysctl -n hw.ncpu)
sudo make install
```

(Note: If ./configure cannot find fuse.h or libfuse-t.dylib in /usr/local, point CPPFLAGS to "/Library/Application Support/fuse-t/include/fuse" and LDFLAGS to "-L/Library/Application Support/fuse-t/lib -Wl,-rpath,/Library/Application Support/fuse-t/lib -lfuse-t".)

Verify your binary:

```bash
which ntfs-3g && ntfs-3g --version
```

## 3. Install the Automount Agent & CLI Helpers

Clone this repository and run ./install.sh:

```bash
chmod +x *.sh
./install.sh
```

What ./install.sh sets up:
1. Installs ntfs-mount and ntfs-clean into /usr/local/bin/.
2. Adds a tightly scoped, visudo-validated rule in /etc/sudoers.d/ntfs-3g so ntfs-3g, umount, mkdir, and rmdir run password-free.
3. Registers a user-session LaunchAgent (~/Library/LaunchAgents/com.local.ntfs-automount.plist) watching /Volumes so newly connected NTFS drives automatically swap from macOS's read-only FSKit mount to read/write ntfs-3g owned by your active GUI user (uid/gid).

## 4. Usage

### Automatic Plug-and-Play

Plug in any NTFS external drive. Within ~3 seconds, ntfs-mount unmounts macOS's read-only volume and remounts it read/write at /Volumes/<VolumeName> (appearing in Finder's sidebar under Locations—ensure External disks and Connected servers are checked in Finder > Settings > Sidebar).

### Safe Disconnect (ntfs-clean)

Before unplugging the USB cable, run:

```bash
ntfs-clean
```

(Or target a specific drive if multiple are connected: ntfs-clean Elements.)
Why ntfs-clean instead of Finder Eject / diskutil eject?
Many desktop USB-SATA enclosures (such as WD Elements) enter a hardware standby state when receiving a SCSI START/STOP UNIT eject command, refusing to re-enumerate until wall power is disconnected. ntfs-clean cleanly unmounts the FUSE-T filesystem and removes the empty /Volumes/<VolumeName> directory without putting the USB bridge to sleep.

Recovering a Hung Port or Yanked Cable (ntfs-clean --recover)

If a cable was unplugged without unmounting first or a USB port stops enumerating drives:

```bash
ntfs-clean --recover
```

This cleans up orphaned ntfs-3g / go-nfsv4 processes, removes stale empty mount directories, and refreshes diskarbitrationd without rebooting.

Logs & Troubleshooting

Check /tmp/ntfs-automount.log for mount/unmount timestamps and diagnostics:

```bash
cat /tmp/ntfs-automount.log
```

## 5. Uninstall

To remove the LaunchAgent, sudoers rule, and helper scripts (leaving your compiled /usr/local/bin/ntfs-3g binary intact):
```bash
./uninstall.sh
```

---

### Final End-to-End Verification Checklist
Once you save `README.md` and run `./install.sh`, test the complete lifecycle once so you know every script in your repo works as advertised:
1. Run `ntfs-clean` to unmount your currently connected `Elements` drive cleanly.
2. Unplug the USB cable, wait 5 seconds, and plug it back in.
3. Wait ~4 seconds and run `cat /tmp/ntfs-automount.log`—you should see `SUCCESS: Mounted /dev/disk7s1 read/write at '/Volumes/Elements'`.
