### AnyKernel3 Ramdisk Mod Script
## OnePlus 8T / 9R SM8250

properties() { '
kernel.string=OnePlus 8T/9R BakaSU + SUSFS
do.devicecheck=1
do.modules=0
do.systemless=0
do.cleanup=1
do.cleanuponabort=0
device.name1=kebab
device.name2=lemonades
device.name3=OnePlus8T
device.name4=OnePlus9R
supported.versions=
supported.patchlevels=
supported.vendorpatchlevels=
'; }

BLOCK=boot;
IS_SLOT_DEVICE=1;
RAMDISK_COMPRESSION=auto;
PATCH_VBMETA_FLAG=0;
NO_MAGISK_CHECK=1;

. tools/ak3-core.sh;

# Image has no appended DTB. Keep the DTB and ramdisk from the ROM's boot image.
split_boot;
flash_boot;
