#!/usr/bin/env python3
"""mk_blank_sd.py - a blank Commander X16 SD card image, made from nothing.

  mk_blank_sd.py <image.img>

The layout is the emulator's blank sdcard.img: 100 MiB, an MBR with one
partition of type $0C (FAT32, LBA) starting at sector 2048 and running to
the end, formatted FAT32 with two sectors a cluster, 32 reserved sectors,
two FATs and the label X16 DISK. The MBR is written here; mtools' mformat
makes the file system (it is told the geometry, the cluster size and a
fixed volume serial, so the image is the same bytes every run). The file
is sparse: a fresh image takes under a megabyte of disk.

build_image.sh then mcopies the staged files into partition 1.
"""
import os, struct, subprocess, sys

SIZE_MIB = 100
START_LBA = 2048                       # the partition's first sector
LABEL = 'X16 DISK'
SERIAL = '0E110010'                    # fixed, for reproducible bytes


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    path = sys.argv[1]
    size = SIZE_MIB * 1024 * 1024
    sectors = size // 512 - START_LBA
    with open(path, 'wb') as f:
        f.truncate(size)
        mbr = bytearray(512)
        # one entry: bootable flag clear, CHS fields at the LBA-era fill
        # values, type $0C, then the start LBA and the sector count
        mbr[446:462] = bytes([0x00, 0xFE, 0xFF, 0xFF, 0x0C, 0xFE, 0xFF, 0xFF]) + struct.pack('<II', START_LBA, sectors)
        mbr[510:512] = b'\x55\xAA'
        f.seek(0)
        f.write(mbr)
    drive = f'{path}@@{START_LBA * 512}'
    subprocess.run(['mformat', '-i', drive, '-F', '-T', str(sectors), '-h', '16', '-s', '32',
                    '-c', '2', '-r', '32', '-v', LABEL, '-N', SERIAL, '::'], check=True)
    print(f'{path}: {SIZE_MIB} MiB, FAT32 partition at LBA {START_LBA}, {sectors} sectors, label {LABEL}')


if __name__ == '__main__':
    main()
