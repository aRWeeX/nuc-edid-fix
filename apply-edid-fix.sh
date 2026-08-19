#!/bin/bash

# Ensure the script is run as root
if [ "$EUID" -ne 0 ]; then
  echo "Please run this script with sudo."
  exit 1
fi

# 1. FAILSAFE: Prevent copying an already-spoofed EDID
if grep -q "drm.edid_firmware" /proc/cmdline; then
    echo "❌ Error: An EDID spoof is currently active in the kernel."
    echo "The system is reading the spoofed file instead of the raw TV hardware."
    echo "Please run ./remove-edid-fix.sh and reboot FIRST before applying a new fix."
    exit 1
fi

echo "Starting NUC EDID spoofing fix..."

# 2. Extract EDID from the live port safely with root permissions
EDID_PATH=$(ls /sys/class/drm/card*-DP-1/edid 2>/dev/null | head -n 1)

if [ -z "$EDID_PATH" ] || [ ! -f "$EDID_PATH" ]; then
    echo "Error: Could not find EDID for DP-1. Is the TV turned on and connected?"
    exit 1
fi

# 3. Create firmware directory and copy EDID
echo "Copying EDID profile to /lib/firmware/edid/..."
mkdir -p /lib/firmware/edid
cp "$EDID_PATH" /lib/firmware/edid/tv-edid.bin

# 4. Sanitize EDID Checksums, Headers, and Extension Overrides
echo "Sanitizing EDID extension count and fixing checksums..."
python3 -c "
path = '/lib/firmware/edid/tv-edid.bin'
try:
    with open(path, 'rb') as f:
        raw = f.read()

    # Limit to the valid 2-block CTA-861 structure (256 bytes)
    data = bytearray(raw[:256])

    # Set Block 0 extension count (Byte 126) to 1
    data[126] = 1

    # Recalculate Block 0 Checksum
    data[127] = (256 - sum(data[0:127]) % 256) % 256

        # Replace the exact crashing bytes with safe 00 padding
    # This prevents the memory crash without shifting the array offsets/hash
    for i in range(128, 253):
        if data[i] == 0xe2 and data[i+1] == 0x78 and data[i+2] == 0x03:
            data[i] = 0x00
            data[i+1] = 0x00
            data[i+2] = 0x00
            print(f' -> Neutralized HDMI Forum override at offset {i} via zero-padding.')

    # Recalculate Block 1 Checksum
    data[255] = (256 - sum(data[128:255]) % 256) % 256

    with open(path, 'wb') as f:
        f.write(data)
    print(' -> EDID successfully sanitized to clean 256-byte payload.')
except Exception as e:
    print(f' -> Warning: Could not process EDID: {e}')
"

# 5. Install Wayland Autostart Scaling Override
# This solves the KDE Wayland cold-boot race condition where the profile is discarded
echo "Installing Wayland KScreen autostart override..."
SUDO_USER=$(logname)
USER_HOME=$(eval echo ~$SUDO_USER)

if [ -n "$SUDO_USER" ] && [ "$SUDO_USER" != "root" ]; then
    mkdir -p "$USER_HOME/.config/autostart"
    cat << 'EOF' > "$USER_HOME/.config/autostart/force-scale.desktop"
[Desktop Entry]
Type=Application
Exec=sh -c 'sleep 5 && kscreen-doctor output.DP-1.scale.2'
Hidden=false
NoDisplay=false
X-GNOME-Autostart-enabled=true
Name=Force TV Scale
EOF
    chown $SUDO_USER:$SUDO_USER "$USER_HOME/.config/autostart/force-scale.desktop"
    echo " -> Wayland scaling override configured for user: $SUDO_USER"
else
    echo " -> Warning: Could not detect standard user. Wayland autostart override skipped."
fi

# 6. Install Initramfs Hook using Debian's official helper function
echo "Installing initramfs persistence hook..."
mkdir -p /etc/initramfs-tools/hooks
cat << 'EOF' > /etc/initramfs-tools/hooks/force-include-edid
#!/bin/sh
PREREQ=""
prereqs() { echo "$PREREQ"; }
case $1 in prereqs) prereqs; exit 0 ;; esac
. /usr/share/initramfs-tools/hook-functions

if [ -f "/lib/firmware/edid/tv-edid.bin" ]; then
    copy_file firmware "/lib/firmware/edid/tv-edid.bin" "/lib/firmware/edid/tv-edid.bin"
fi
EOF
chmod +x /etc/initramfs-tools/hooks/force-include-edid

# 7. Update GRUB safely
GRUB_FILE="/etc/default/grub"
NEW_PARAMS="drm.edid_firmware=DP-1:edid/tv-edid.bin video=DP-1:e"

if grep -q "$NEW_PARAMS" "$GRUB_FILE"; then
    echo "GRUB already contains the fix parameters. Skipping GRUB edit."
else
    echo "Adding parameters to GRUB..."
    sed -i "s|^\(GRUB_CMDLINE_LINUX_DEFAULT=\".*\)\"|\1 $NEW_PARAMS\"|" "$GRUB_FILE"
fi

# 8. Rebuild boot files
echo "Updating GRUB..."
update-grub

echo "Updating initramfs (this will take a moment)..."
update-initramfs -u

echo ""
echo "✅ Success! The EDID spoofing fix has been applied."
echo "Please reboot your system to activate the changes."
