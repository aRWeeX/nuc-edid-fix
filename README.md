# NUC EDID Spoofing Fix for KDE Plasma

This repository contains automated Bash scripts to fix a hardware handshake bug and desktop scaling reset issue on Intel NUCs running KDE Plasma connected to modern displays (such as TCL / "Beyond TV" sets).

## The Problem

- **Handshake Drop:** When modern displays enter standby, they completely cut power to their EDID and Hot-Plug Detect (HPD) lines. The Intel NUC registers this as a physical disconnect, dropping active output configurations.
- **Corrupt Extension Metadata:** Display firmware updates (especially on TCL / Beyond TV sets) often hardcode an HDMI Forum Data Block signaling 3 extension blocks (`0xe2 0x78 0x03`), pointing to blocks that don't exist within the standard 256-byte payload.
- **KScreen Memory Crash:** When KDE Plasma's `libkscreen` strictly parses this malformed metadata on a cold boot, it triggers a catastrophic heap memory corruption (`malloc_consolidate(): unaligned fastbin chunk detected`). This aborts the parse, forces KDE to discard the monitor profile, and resets 200% scaling to 100%.
- **Wayland Race Condition:** Even with a clean EDID, KDE Plasma Wayland starts so fast on a cold boot that it queries the monitor before the graphics driver fully initializes the connection, temporarily assuming a 100% legacy fallback.

## The Solution

These scripts implement a dual-layer fix: **Kernel EDID Spoofing** for the handshake bug, and **Wayland Autostart Injection** for the scaling retention.

1. Extracts the live EDID profile while the display is connected and active.
2. Neutralizes the crashing HDMI Forum Extension Override (`0xe2 0x78 0x03`) by surgically zero-padding it to `0x00 0x00 0x00` (Audio Block 0). This eliminates the `malloc` crash in Qt while perfectly preserving the cryptographic hash length and array offsets of the monitor profile.
3. Installs a Wayland-native `.desktop` autostart script that waits for the compositor to settle, then fires `kscreen-doctor` to forcefully assert a 200% layout, completely bypassing the cold-boot race condition.
4. Injects an `initramfs` hook to permanently include the sanitized EDID in the early boot RAM disk.
5. Configures GRUB with `drm.edid_firmware=DP-1:edid/tv-edid.bin video=DP-1:e` to load the profile at boot and keep the display pipeline permanently active.

---

## Usage

### 1. Make Scripts Executable

```bash
chmod +x apply-edid-fix.sh
chmod +x remove-edid-fix.sh
```

### 2. Applying the Fix

**Prerequisites:**

- **OS:** This script is specifically designed for **Debian/Ubuntu-based distributions** (e.g., Ubuntu, Kubuntu, KDE Neon, Linux Mint) as it relies on Debian-specific utilities like `update-grub` and `update-initramfs`.
- The TV must be powered on and displaying the desktop before running this script.
- No previous EDID spoof can be active in `/proc/cmdline`. If replacing an older fix, run `./remove-edid-fix.sh` and reboot first.

Run the installer:

```bash
sudo ./apply-edid-fix.sh
```

- Captures and sanitizes the EDID to a clean 256-byte payload.
- Installs the persistence hook in `/etc/initramfs-tools/hooks/`.
- Updates `/etc/default/grub`, runs `update-grub`, and regenerates the `initramfs`.
- **Reboot** the machine to activate the Early KMS injection.

### 3. Removing the Fix

To restore default system behavior:

```bash
sudo ./remove-edid-fix.sh
```

- Deletes `/lib/firmware/edid/tv-edid.bin` and the `initramfs` hook.
- Strips kernel injection parameters from `/etc/default/grub`.
- Updates GRUB, regenerates `initramfs`, and restores stock boot behavior after a reboot.

---

## Technical Specifications

- **Target Port:** `DP-1` (standard for Intel NUC Type-C / DP-to-HDMI outputs).
- **Structure Validation:** Restricts payload to Base EDID (Block 0) + CTA-861 Extension (Block 1) while preserving all HDR, audio formats, and 4K/120Hz modes without dummy padding.
- **Session Stability:** Eliminates the `kscreen-doctor` / `libkscreen` `malloc_consolidate` memory crash, and uses native `.desktop` session scheduling to permanently preserve desktop scale settings across cold restarts.
