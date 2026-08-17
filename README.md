# NUC EDID Spoofing Fix for KDE Plasma

This repository contains automated Bash scripts to fix a hardware handshake bug and desktop scaling reset issue on Intel NUCs running KDE Plasma connected to modern displays (such as TCL / "Beyond TV" sets).

## The Problem

- **Handshake Drop:** When modern displays enter standby, they completely cut power to their EDID and Hot-Plug Detect (HPD) lines. The Intel NUC registers this as a physical disconnect, dropping active output configurations.
- **Corrupt Extension Metadata:** Display firmware often includes an HDMI Forum Data Block signaling 3 extension blocks (4 blocks total / 512 bytes), despite the EEPROM physically containing only 256 bytes (2 blocks).
- **User-Space Parser Crashes:** Zero-padded dummy blocks satisfy the kernel DRM driver but trigger heap corruption (`malloc_consolidate`) in Qt / `libkscreen` (`kscreen-doctor`), causing KDE Plasma to discard monitor layout profiles and reset 200% scaling to 100% on cold reboots.

## The Solution

These scripts implement a sanitized **Kernel EDID Spoofing** workflow:

1. Extracts the live EDID profile while the display is connected and active.
2. Sanitizes the binary down to a valid 256-byte (2-block) CTA-861 payload.
3. Sets the Extension Block Count (Byte 126) to `1` and neutralizes the HDMI Forum Extension Override byte (`0xe2 0x78 0x03` → `0xe2 0x78 0x01`).
4. Recalculates both 128-byte block checksums.
5. Injects an `initramfs` hook to permanently include the sanitized EDID in the early boot RAM disk.
6. Configures GRUB with `drm.edid_firmware=DP-1:edid/tv-edid.bin video=DP-1:e` to load the profile at boot and keep the display pipeline permanently active.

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
- **Session Stability:** Eliminates `kscreen-doctor` / `libkscreen` crashes during user login, permanently preserving desktop scale settings across cold restarts.
