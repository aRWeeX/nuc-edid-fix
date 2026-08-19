#!/bin/bash

# Ensure the script is run as root
if [ "$EUID" -ne 0 ]; then
  echo "Please run this script with sudo."
  exit 1
fi

echo "Removing NUC EDID spoofing fix..."

# 1. Remove the EDID firmware file and initramfs hook
FIRMWARE_FILE="/lib/firmware/edid/tv-edid.bin"
HOOK_FILE="/etc/initramfs-tools/hooks/force-include-edid"

if [ -f "$FIRMWARE_FILE" ]; then
    echo "Removing spoofed EDID file..."
    rm -f "$FIRMWARE_FILE"
else
    echo "EDID file not found. Skipping."
fi

if [ -f "$HOOK_FILE" ]; then
    echo "Removing initramfs hook..."
    rm -f "$HOOK_FILE"
else
    echo "Initramfs hook not found. Skipping."
fi

# 2. Remove parameters from GRUB
GRUB_FILE="/etc/default/grub"
PARAMS_TO_REMOVE="drm.edid_firmware=DP-1:edid/tv-edid.bin video=DP-1:e"

echo "Cleaning up GRUB..."
sed -i "s| $PARAMS_TO_REMOVE||g" "$GRUB_FILE"
sed -i "s|$PARAMS_TO_REMOVE ||g" "$GRUB_FILE"
sed -i "s|$PARAMS_TO_REMOVE||g" "$GRUB_FILE"

# 3. Remove the Wayland autostart override script
SUDO_USER=$(logname 2>/dev/null)
if [ -n "$SUDO_USER" ] && [ "$SUDO_USER" != "root" ]; then
    USER_HOME=$(eval echo ~$SUDO_USER)
    AUTOSTART_FILE="$USER_HOME/.config/autostart/force-scale.desktop"
    if [ -f "$AUTOSTART_FILE" ]; then
        echo "Removing Wayland autostart scaling script..."
        rm -f "$AUTOSTART_FILE"
    fi
fi

# 4. Rebuild boot files
echo "Updating GRUB..."
update-grub

echo "Updating initramfs (this will take a moment)..."
update-initramfs -u

echo ""
echo "🧹 Success! The EDID spoofing fix has been completely removed."
echo "Please reboot your system to return to default behavior."
