#!/usr/bin/env bash
# Pack a staging directory into an X16 SD card image (MBR partition map + FAT32).
#
# The image passed in is expected to already be a copy of the blank template
# (the emulator's sdcard.img, an empty 100MB MBR+FAT32 image). This script finds
# partition 1 and mcopies every staged file into the root of its FAT32 volume.
# Uses mtools only: no root, no loop mount.
#
# Usage: build_image.sh <image.img> <stage-dir>
set -euo pipefail

img=$1
stage=$2

# Partition 1 start: the LBA at MBR offset 454 (0x1C6), 4 bytes little-endian,
# times the 512-byte sector size. Read it rather than hardcoding, so a changed
# template still works.
lba=$(od -An -tu4 -j454 -N4 "$img" | tr -d ' ')
off=$((lba * 512))

shopt -s nullglob
files=("$stage"/*)
if [ ${#files[@]} -eq 0 ]; then
    echo "build_image: no files staged in $stage" >&2
    exit 1
fi

for f in "${files[@]}"; do
    mcopy -o -i "$img@@$off" "$f" ::
done

echo "build_image: packed ${#files[@]} file(s) into $img (partition offset $off):"
mdir -i "$img@@$off" ::
