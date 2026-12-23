# The commander file

This document describes the format of a saved commander file. The file holds the 76-byte commander data block from the BBC Master version, followed by an extension with the additional data used by the port, such as progress in the new missions.

## The file

A commander file is 256 bytes long:

| Bytes | Size | Contents |
| --- | --- | --- |
| 0 to 75 | 76 | The commander data block, in the same format as the BBC Master version |
| 76 to 255 | 180 | The extension |

The BBC Master version also saves 256 bytes, but uses only the first 76 and sets the rest to zero. The extension uses this spare space, so the size of the file is unchanged.

## The commander data block (bytes 0 to 75)

The layout of this block is unchanged from the BBC Master version. The names and offsets match those in the original source.

| Offset | Size | Name | Contents |
| --- | --- | --- | --- |
| 0 | 1 | `TP` | Mission status. Bits 0-1 are for mission 1 (the Constrictor): `%01` in progress, `%11` once the Constrictor is destroyed but before the debriefing, and `%10` when it is finished. Bits 2-3 are for mission 2 (the Thargoid plans): `%01` in progress, `%10` once the plans are picked up, and `%11` when it is finished. Bit 4 is set once the Trumble has been offered. Bit 5 is used by the port. Bits 6-7 are unused, and a file with bit 7 set is rejected |
| 1 | 1 | `QQ0` | Present system, galactic x-coordinate |
| 2 | 1 | `QQ1` | Present system, galactic y-coordinate |
| 3 | 6 | `QQ21` | The three 16-bit seeds of system 0 of the present galaxy |
| 9 | 4 | `CASH` | Cash, in tenths of a credit, high byte first |
| 13 | 1 | `QQ14` | Fuel, in tenths of a light year |
| 14 | 1 | `COK` | Competition flags |
| 15 | 1 | `GCNT` | Galaxy number, 0 to 7 |
| 16 | 4 | `LASER` | Front, rear, left and right lasers |
| 20 | 2 | | Unused (originally for up and down lasers) |
| 22 | 1 | `CRGO` | Cargo capacity |
| 23 | 17 | `QQ20` | The cargo hold, one byte per item |
| 40 | 1 | `ECM` | E.C.M. |
| 41 | 1 | `BST` | Fuel scoops |
| 42 | 1 | `BOMB` | Energy bomb |
| 43 | 1 | `ENGY` | Energy unit |
| 44 | 1 | `DKCMP` | Docking computer |
| 45 | 1 | `GHYP` | Galactic hyperdrive |
| 46 | 1 | `ESCP` | Escape pod |
| 47 | 1 | | Unused |
| 48 | 2 | `TRIBBLE` | Trumbles in the hold |
| 50 | 1 | `TALLYL` | Combat rank, fraction |
| 51 | 1 | `NOMSL` | Missiles |
| 52 | 1 | `FIST` | Legal status |
| 53 | 17 | `AVL` | Market availability, one byte per item |
| 70 | 1 | `QQ26` | Market random byte |
| 71 | 2 | `TALLY` | Combat rank, kills |
| 73 | 1 | `SVC` | Save counter |
| 74 | 1 | `CHK2` | `CHK` EOR `$A9` |
| 75 | 1 | `CHK` | Checksum of bytes 0 to 73 |

## The extension (bytes 76 to 255), version 1

Offsets are given from the start of the file and from the start of the extension. System numbers run from 0 to 255, in the order in which the systems of a galaxy are generated.

| File offset | Extension offset | Size | Name | Contents |
| --- | --- | --- | --- | --- |
| 76 | 0 | 1 | `X_VER` | Version: 0 for no extension, 1 for this layout |
| 77 | 1 | 1 | `X_FLAGS` | Flags (not used) |
| 78 | 2 | 1 | `X_TP2` | Status of the new missions. Bits 0-1 are for [ Classified ], bits 2-3 for [ Classified ] and bits 4-5 for [ Classified ]. Each pair is `%00` for not started, `%01` for in progress, `%11` for completed but not yet debriefed, and `%10` for finished. Bits 6-7 are unused |
| 79 | 3 | 2 | `X_NOVA` | The system number for [ Classified ], then its galaxy number (0 to 7) |
| 81 | 5 | 2 | `X_INVA` | The system number for [ Classified ], then its galaxy number (0 to 7) |
| 83 | 7 | 1 | `X_EQ2` | New equipment. Bit 0 is [ Classified ], bit 1 is [ Classified ] and bit 2 is the Stellar Compass. Bits 3-7 are unused |
| 84 | 8 | 8 | `X_MISS` | Mission records. In the first byte, bits 0 and 1 are [ Classified ], and bit 2 is set once a Trumble has been bought. The rest is unused |
| 92 | 16 | 162 | `X_BBS` | The contracts board. The first 37 bytes are used (see below) and the other 125 are reserved |
| 254 | 178 | 1 | `X_CHK` | Checksum, first byte |
| 255 | 179 | 1 | `X_CHK2` | Checksum, second byte |

### The contracts board (`X_BBS`)

Values of more than one byte are stored low byte first.

| File offset | Board offset | Size | Contents |
| --- | --- | --- | --- |
| 92 | 0 | 4 | The game clock, in game minutes |
| 96 | 4 | 3 | The player's standing for Courier, Bounty Hunter and Covert contracts, one byte each. The tiers start at 32, 96 and 224 |
| 99 | 7 | 2 | The galactic x- and y-coordinates of the destination of the last contract accepted |
| 101 | 9 | 16 | The current contract, or all zeros when there is none (see below) |
| 117 | 25 | 12 | The text of the current contract: seven bytes for the variant used in each part of the text (0 where a part is not used), four bytes for the seed of the text generator, and one byte for the system number of the issuing station |
| 129 | 37 | 125 | Reserved |

### The current contract

The current contract takes up 16 bytes:

| File offset | Contract offset | Size | Contents |
| --- | --- | --- | --- |
| 101 | 0 | 1 | The contract type in bits 0-3 (1 to 14, or 0 for no contract), and the subtype of a classified contract in bits 4-6 |
| 102 | 1 | 1 | The system number of the destination, in the current galaxy |
| 103 | 2 | 4 | The deadline, as a time on the game clock in game minutes |
| 107 | 6 | 2 | The payment on completion, in whole credits |
| 109 | 8 | 1 | The type of goods, for freight, express, supply, salvage and contraband contracts |
| 110 | 9 | 1 | The amount: tonnes of goods, number of kills, or hours for a survey |
| 111 | 10 | 2 | The seed used to generate the names in the contract |
| 113 | 12 | 1 | The cargo space reserved, in tonnes, or 255 for a passenger, who takes the whole hold |
| 114 | 13 | 1 | The government of the issuing station |
| 115 | 14 | 1 | The progress so far: number of kills, or hours for a survey |
| 116 | 15 | 1 | The minutes into the current hour of a survey |

## Loading and saving

Every commander file saved by the port has an extension, even when nothing in it has been used. Unused and reserved bytes are saved as zero and ignored when loading.

An extension with an unknown version number or an incorrect checksum is treated as empty, and the commander data block is loaded as normal. A fault in the extension therefore never causes the commander to be lost.

Any future change to the layout will have a new version number, so that existing files can still be read.
