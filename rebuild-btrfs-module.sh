#!/bin/bash
set -e

# Synology Btrfs Kernel Module Rebuild Script
# This script rebuilds the btrfs kernel module with Synology compatibility patch

KERNEL_VERSION=$(uname -r)
KERNEL_MAJOR=$(echo $KERNEL_VERSION | cut -d. -f1,2)
KERNEL_FULL=$(echo $KERNEL_VERSION | cut -d- -f1)
PATCH_FILE="btrfs-synology-compat.patch"

echo "=========================================="
echo "Synology Btrfs Module Rebuild Script"
echo "=========================================="
echo "Current kernel: $KERNEL_VERSION"
echo "Kernel version: $KERNEL_FULL"
echo ""

# Check if patch file exists
if [ ! -f "$PATCH_FILE" ]; then
    echo "Error: Patch file '$PATCH_FILE' not found!"
    echo "Please download it from:"
    echo "https://raw.githubusercontent.com/limitcool/synology-btrfs-kernel-patch/main/btrfs-synology-compat.patch"
    exit 1
fi

# Check if running as root
if [ "$EUID" -ne 0 ]; then
    echo "Error: This script must be run as root (use sudo)"
    exit 1
fi

echo "Step 1: Downloading kernel source..."
cd /tmp
if [ ! -f "linux-${KERNEL_FULL}.tar.xz" ]; then
    wget -q --show-progress https://cdn.kernel.org/pub/linux/kernel/v${KERNEL_MAJOR%%.*}.x/linux-${KERNEL_FULL}.tar.xz
else
    echo "Kernel source already downloaded, skipping..."
fi

echo ""
echo "Step 2: Extracting kernel source..."
if [ -d "linux-${KERNEL_FULL}" ]; then
    echo "Removing old source directory..."
    rm -rf "linux-${KERNEL_FULL}"
fi
tar xf linux-${KERNEL_FULL}.tar.xz
cd linux-${KERNEL_FULL}

echo ""
echo "Step 3: Applying Synology compatibility patch..."
patch -p1 < "$PATCH_FILE"

echo ""
echo "Step 4: Preparing build environment..."
cp /boot/config-${KERNEL_VERSION} .config
make oldconfig > /dev/null 2>&1
make prepare > /dev/null 2>&1
make scripts > /dev/null 2>&1

if [ -f "/lib/modules/${KERNEL_VERSION}/build/Module.symvers" ]; then
    cp /lib/modules/${KERNEL_VERSION}/build/Module.symvers .
else
    echo "Warning: Module.symvers not found, continuing anyway..."
fi

echo ""
echo "Step 5: Compiling btrfs module..."
make M=fs/btrfs modules

if [ ! -f "fs/btrfs/btrfs.ko" ]; then
    echo "Error: Module compilation failed!"
    exit 1
fi

echo ""
echo "Step 6: Backing up original module..."
if [ ! -f "/lib/modules/${KERNEL_VERSION}/kernel/fs/btrfs/btrfs.ko.backup" ]; then
    cp /lib/modules/${KERNEL_VERSION}/kernel/fs/btrfs/btrfs.ko \
       /lib/modules/${KERNEL_VERSION}/kernel/fs/btrfs/btrfs.ko.backup
    echo "Original module backed up to btrfs.ko.backup"
else
    echo "Backup already exists, skipping..."
fi

echo ""
echo "Step 7: Replacing kernel module..."
cp fs/btrfs/btrfs.ko /lib/modules/${KERNEL_VERSION}/kernel/fs/btrfs/
depmod -a

echo ""
echo "=========================================="
echo "✅ Module rebuild completed successfully!"
echo "=========================================="
echo ""
echo "Next steps:"
echo "1. Reboot your system, or"
echo "2. Manually reload the module:"
echo "   sudo modprobe -r btrfs"
echo "   sudo modprobe btrfs"
echo "   sudo mount -a"
echo ""
echo "To restore original module:"
echo "   sudo cp /lib/modules/${KERNEL_VERSION}/kernel/fs/btrfs/btrfs.ko.backup \\"
echo "           /lib/modules/${KERNEL_VERSION}/kernel/fs/btrfs/btrfs.ko"
echo "   sudo depmod -a"
echo ""
