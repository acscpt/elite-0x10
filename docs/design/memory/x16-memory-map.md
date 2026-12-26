# X16 memory map

The Commander X16 has a 16-bit address bus, so the processor can address 64 KB directly. It also has between 512 KB and 2 MB of banked RAM, divided into banks of 8 KB. One bank at a time is visible at `$A000-$BFFF`, selected by a register in zero page. Elite 0x10 needs only the 64 banks of a 512 KB machine, so it runs on every X16. The hardware is described in the [X16 memory map reference](https://github.com/X16Community/x16-docs/blob/master/X16%20Reference%20-%2008%20-%20Memory%20Map.md).

Zero page is the first 256 bytes of memory. It takes fewer cycles to access than the rest, so, as on the BBC Master, it is used for the game's most critical variables (see [the zero page layout](zp-layout-assignment.md)).

## Where it all goes

The general strategy is to keep the hot path in low RAM, below `$A000`. This is the code and data used in flight: the flight loop, the interrupt handler, and anything else that runs on every frame. The one exception is the ship blueprints, which have a bank of their own. That bank is selected by default during flight, so the blueprints are always to hand, and moving them freed low RAM for the port's extra routines.

Banked RAM holds the cold path, which is mainly the docked and F-key screens. Some of these can also be opened in flight. The space view is not being drawn at that point, so their bank can safely be switched in.

The VERA graphics adapter has a further 128 KB of video RAM (VRAM). All the graphical assets are copied there from banked RAM at boot.

## Main memory

| Address | Bytes | Contents |
| --- | --- | --- |
| `$0000-$00FF` | 256 | [Zero page](zp-layout-assignment.md) |
| `$0100-$01FF` | 256 | CPU stack |
| `$0200-$03FF` | 512 | KERNAL variables, vectors and buffers |
| `$0400-$07FF` | 1,024 | File buffer and lookup tables (see [the low block](#the-low-block)) |
| `$0801-$080C` | 12 | BASIC program, `10 SYS 2061` |
| `$080D-$3480` | 11,380 | The port's code, starting with the boot code, whose memory is reused once the game starts (see below) |
| `$3481-$3DBC` | 2,364 | `K%` workspace |
| `$3DBD-$4226` | 1,130 | `WP` workspace |
| `$4227-$81FE` | 16,344 | The original game code |
| `$81FF-$8312` | 276 | More of the port's code: the mirrored turning routines and the stubs for the BBC's operating system calls |
| `$8313-$8D8D` | 2,683 | The port's tables, and the drawing routines that are linked among them, such as the clipper |
| `$8D8E-$8F8C` | 511 | The port's variables |
| `$8F8D-$95FF` | 1,651 | Free |
| `$9600-$98FF` | 768 | Quarter square table, low bytes (`qsq_lo`) |
| `$9900-$9BFF` | 768 | Quarter square table, high bytes (`qsq_hi`) |
| `$9C00-$9EFF` | 768 | Log tables (`log`, `logL`, `alogh`) |
| `$9F00-$9FFF` | 256 | I/O: the two VIAs, VERA and the YM2151 |
| `$A000-$BFFF` | 8,192 | Banked RAM window |
| `$C000-$FFFF` | 16,384 | Banked ROM window: KERNAL, BASIC and DOS |

The program file is loaded at `$0801` and runs up to `$9EFF`. The log and quarter square tables at the top have fixed addresses, because the routines that use them need each table to start on a page boundary. The addresses from `$080D` up to the free space change whenever the code changes.

The file begins with a one-line BASIC program, `10 SYS 2061`, so that the game can be started with `RUN`. This jumps to `$080D` (2061), the first instruction of the boot code.

The port's code includes the interrupt handler and the code for drawing, the keyboard, text, sound, the dashboard and bank switching. The original game code is what remains after some routines were moved to banks 3, 4 and 25. Of the original workspaces, `K%` holds the ship data blocks and line heaps, `WP` holds the game's variables, and `XX3` is the heap used for calculations.

The boot code, at `$080D-$0970`, is only needed until the game starts, so the `XX3` heap and the scratch variables of the line, clipping and sun routines share its memory, at `$0832-$0964`. This saves 307 bytes. The heap used to be part of the program file, where it was all zeroes, so the boot clears this memory to zero as its last step. The boot's first routine, `start`, calls the others in turn and then jumps to `BEGIN`, so it is still running at that point, and the shared memory begins after it. The heap is only used when drawing ships and explosions, and when one ship launches another, such as a missile. The scratch variables are only used by the game's drawing routines, as the splash screen has its own. None of this code runs during the boot. The interrupt handler, which is installed during the boot and keeps running into the game, does not use this memory either.

## The low block

| Address | Bytes | Label | Contents |
| --- | --- | --- | --- |
| `$0400-$0413` | 20 | `DIO_NAME` | The filename for a disk operation |
| `$0414-$0513` | 256 | `commbuf` | The commander file buffer |
| `$0514-$0542` | 47 | | Free |
| `$0543-$0554` | 18 | `slope_row` | The start of each row in `slope_tab` |
| `$0555-$05FF` | 171 | `slope_tab` | The slopes of short lines |
| `$0600-$06BF` | 192 | `rowtab_lo` | The address of each screen row, low bytes |
| `$06C0-$06DF` | 32 | `sne_tab` | A copy of the sine table |
| `$06E0-$06FF` | 32 | `act_tab` | A copy of the arctan table |
| `$0700-$07BF` | 192 | `rowtab_hi` | The address of each screen row, high bytes |
| `$07C0-$07FF` | 64 | | Free |

The lookup tables are copied here from bank 5 at boot. Each one lies within a single page, so an indexed read never takes the extra cycle needed to cross a page boundary.

The free bytes after `commbuf` protect the tables from a commander file that is slightly longer than 256 bytes.

## Banked RAM

| Bank | Constant | Bytes | Contents | Selected |
| --- | --- | --- | --- | --- |
| 0 | `BANK_KERNAL` | | The KERNAL's workspace | During the keyboard scan |
| 1 | `BANK_BLUEPRINTS` | 8,192 | The ship blueprints and their index, `XX21` | By default |
| 2 | `TOKEN_BANK` | 7,936 | The text token tables, and the sine and arctan tables | While printing text |
| 3 | `BANK_SCREENS` | 6,192 | The charts, system data and status screens, the title screen, galactic hyperspace, and the code that moves the Trumbles | While one of them is running |
| 4 | `BANK_DOCKED` | 4,708 | The market, equipment, disk and About screens | While one of them is running |
| 5 | `BOOT_BANK` | 7,132 | The splash screen, the setup code and the tables for the low block | At boot only |
| 6 | `BANK_DISKIO` | 418 | The disk commands | During a disk operation |
| 7-8 | `BANK_DASHBASE` | 8,960 | The dashboard background, 320 by 56 pixels | When it is copied to a buffer |
| 9 | `BANK_COMMS` | 5,391 | The comms terminal | While it is open |
| 10 | `BANK_ZSMKIT` | 5,380 | ZSMKit, the music library | While it is running |
| 11-23 | `BANK_MUSIC` | 100,807 | The docking music | While it is playing |
| 24 | `BANK_HYPER` | 5,892 | The hyperspace sequence and its sound | During a jump |
| 25 | `BANK_HANGAR` | 2,262 | The docking sequence and the hangar | While docking or docked |
| 26 | `BANK_LAUNCH` | 1,805 | The launch sequence | During a launch |
| 27-29 | | | Free | |
| 30-31 | `BANK_TITLE` | 15,942 | The title music | While it is playing |
| 32 | `BANK_ROUTE` | 2,593 | The route planner for the charts | While plotting a route |
| 33 | `BANK_MISSIONS` | 3,702 | The new missions, the commander file extension and the ships used in contracts | When one of them is needed |
| 34 | `BANK_CONTRACTS` | 7,831 | The contracts board | While it is running |
| 35-38 | `BANK_CONTEXT` | 25,206 | The text of the contracts | While it is being read |
| 39 | `BANK_CONSTR` | 2,139 | Fixed text for the contracts, and the in-flight messages | While it is being read |
| 40 | `BANK_ABOUT` | 1,270 | The text of the About screen | While the About screen is open |
| 41-47 | `BANK_VOICE` | 57,185 | The recorded voice phrases | While a phrase is playing |
| 48-53 | | 42,112 | The assets to be copied to VRAM | At boot only |
| 54-63 | | | Free | |

The sizes do not include any variables that a bank holds after its code.

### Switching banks

Bank 1 is selected unless another bank is needed, so the original code can read the ship blueprints without any changes.

Code that needs a different bank saves the current bank number on a small stack, `bank_stack`, selects its own bank, and restores the previous one when it has finished. Bank switches can be nested. For example, a screen in bank 3 can print text from bank 2 and then return to bank 3. Text tokens, which can refer to other tokens many levels deep, only switch banks at the first level, so printing text uses only one entry. The stack has eight entries, and the BBC's hangar after docking uses four, as its code in the hangar bank calls the console's power-down in the launch bank, which calls the music's fade in the docked bank.

Where an original routine has been moved to a bank, a short routine with the same name remains in low RAM. It switches to the correct bank and calls the moved code, so nothing that uses the routine has to change.

The interrupt handler also restores whichever bank was selected when it started. It uses bank 0 for the keyboard scan, bank 10 for music, bank 33 for the missions and banks 41 to 47 for the voice.

### Loading the banks

The contents of all the banks are in one file, `ELITE-0X10.DAT`, which is loaded into memory starting at bank 1. The KERNAL's `LOAD` routine moves on to the next bank each time it reaches the end of the window, so a single `LOAD` fills every bank. Data that is larger than 8 KB, such as the music, continues into the banks that follow, and the code that reads it changes bank in the same way.

The VRAM assets are at the end of the file. A short routine at `$0400` copies them to VRAM at boot, before the low block is filled with its tables.

## VRAM

| Address | Bytes | Contents |
| --- | --- | --- |
| `$00000-$095FF` | 38,400 | Bitmap buffer A |
| `$09600-$09FEF` | 2,544 | Free |
| `$09FF0-$09FFF` | 16 | FX multiplier result |
| `$0A000-$0A5FF` | 1,536 | Dashboard divider and compass box |
| `$0A600-$0A8FF` | 768 | Free |
| `$0A900-$0AAFF` | 512 | Viewport frame |
| `$0AB00-$0ABBF` | 192 | Missile indicators |
| `$0ABC0-$0AFFF` | 1,088 | Free |
| `$0B000-$0BFFF` | 4,096 | Scanner blips |
| `$0C000-$0CFFF` | 4,096 | Scanner ping, frames 8 and 9 |
| `$0D000-$0DFFF` | 4,096 | Text layer map |
| `$0E000-$0EAFF` | 2,816 | Dashboard bars |
| `$0EB00-$0F3FF` | 2,304 | Chart cursor, compass ball and laser reticles |
| `$0F400-$0FEFF` | 2,816 | Trumbles |
| `$0FF00-$0FFFF` | 256 | Free |
| `$10000-$195FF` | 38,400 | Bitmap buffer B |
| `$19600-$196FF` | 256 | Free |
| `$19700-$1D7FF` | 16,640 | Scanner, scanner ping frames 1 to 7, and zoom label |
| `$1D800-$1E9FF` | 4,608 | Dashboard labels and compass crosshairs |
| `$1EA00-$1EFFF` | 1,536 | Dashboard lamps |
| `$1F000-$1F7FF` | 2,048 | KERNAL character set |
| `$1F800-$1F9BF` | 448 | Not used by the game |
| `$1F9C0-$1F9FF` | 64 | PSG registers |
| `$1FA00-$1FBFF` | 512 | Palette |
| `$1FC00-$1FFFF` | 1,024 | Sprite attributes |

The sprite images are copied to VRAM once, at boot. The scanner ping is split between two areas, which is possible because each frame of a sprite has its own address.

VERA's FX multiplier writes its 32-bit result to VRAM. The line drawing code reads it from `$09FF0` when calculating the slope of a line.
