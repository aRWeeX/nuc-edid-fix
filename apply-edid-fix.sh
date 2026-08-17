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

    # Patch HDMI Forum Extension Override (Extended Tag 0x78) from 3 to 1
    # This prevents the kernel DRM driver from requesting non-existent blocks 2 and 3
    for i in range(128, len(data) - 2):
        if data[i] == 0xe2 and data[i+1] == 0x78 and data[i+2] == 0x03:
            data[i+2] = 0x01
            print(f' -> Neutralized HDMI Forum override at offset {i}.')

    # Recalculate Block 1 Checksum
    data[255] = (256 - sum(data[128:255]) % 256) % 256

    with open(path, 'wb') as f:
        f.write(data)
    print(' -> EDID successfully sanitized to clean 256-byte payload.')
except Exception as e:
    print(f' -> Warning: Could not process EDID: {e}')
"

# 5. Install Initramfs Hook using Debian's official helper function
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

# 6. Update GRUB safely
GRUB_FILE="/etc/default/grub"
NEW_PARAMS="drm.edid_firmware=DP-1:edid/tv-edid.bin video=DP-1:e"

if grep -q "$NEW_PARAMS" "$GRUB_FILE"; then
    echo "GRUB already contains the fix parameters. Skipping GRUB edit."
else
    echo "Adding parameters to GRUB..."
    sed -i "s|^\(GRUB_CMDLINE_LINUX_DEFAULT=\".*\)\"|\1 $NEW_PARAMS\"|" "$GRUB_FILE"
fi

# 7. Rebuild boot files
echo "Updating GRUB..."
update-grub

echo "Updating initramfs (this will take a moment)..."
update-initramfs -u

echo ""
echo "✅ Success! The EDID spoofing fix has been applied."
echo "Please reboot your system to activate the changes."