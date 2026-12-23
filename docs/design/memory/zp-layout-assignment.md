# X16 zero page layout

Wherever possible, the port keeps zero page variables at the same addresses as the BBC Master version, so that the original code can use them unchanged. Eighteen bytes are reserved for the X16: the two bank registers at `$00-$01`, and the KERNAL workspace at `$80-$8F`. The 16 variables that the BBC Master version keeps in that workspace are moved to `$EC-$FB`. The port adds three variables of its own at `$FC-$FE`, and 15 bytes are free.

The original variables are documented in the [original source](https://elite.bbcelite.com/master/main/workspace/zp.html). The X16 details in this document are for ROM R49.

## The zero page map

| Address | Label | Bytes | Use |
| --- | --- | --- | --- |
| `$00` | | 2 | Reserved for the bank registers, `RAM_BANK` and `ROM_BANK` |
| `$02` | | 1 | Free (`MOS` in the BBC Master version) |
| `$03` | `RAND` | 4 | The seeds of the random number generator, `DORND` |
| `$07` | `T1` | 1 | Temporary |
| `$08` | `T2` | 1 | Unused, as in the BBC Master version |
| `$09` | `T3` | 1 | Unused, as in the BBC Master version |
| `$0A` | `T4` | 1 | Unused, as in the BBC Master version |
| `$0B` | `SC` | 1 | The low byte of `SC(1 0)`, a pointer used in `KS2` and `KILLSHP`. Also a temporary in `TT26` and `DETOK2` |
| `$0C` | `SCH` | 1 | The high byte of `SC(1 0)` |
| `$0D` | `P` | 4 | Temporary |
| `$11` | `XC` | 1 | The text cursor's column |
| `$12` | `COL` | 1 | The colour for drawing |
| `$13` | `YC` | 1 | The text cursor's row |
| `$14` | `QQ17` | 1 | The flags for printing text tokens, such as capitals |
| `$15` | `XX2`, `K3` | 14 | The visibility of a ship's faces in `LL9`. `K3` is a temporary at the same address |
| `$23` | `K4` | 2 | Temporary |
| `$25` | `XX16` | 18 | A block of temporaries |
| `$37` | `XX0` | 2 | The address of a ship blueprint |
| `$39` | `INF` | 2 | The address of a ship data block |
| `$3B` | `V` | 2 | Temporary, usually an address |
| `$3D` | `XX` | 2 | Temporary 16-bit x-coordinate |
| `$3F` | `YY` | 2 | Temporary 16-bit y-coordinate |
| `$41` | `SUNX` | 2 | The x-coordinate of the sun's centre line |
| `$43` | `BETA` | 1 | The pitch angle, -8 to +8 |
| `$44` | `BET1` | 1 | The magnitude of the pitch angle, 0 to 8 |
| `$45` | `QQ22` | 2 | The two hyperspace countdowns |
| `$47` | `ECMA` | 1 | The E.C.M. countdown |
| `$48` | `ALP1` | 1 | The magnitude of the roll angle, 0 to 31 |
| `$49` | `ALP2` | 2 | The sign of the roll angle, and its opposite |
| `$4B` | `XX15`, `X1` | 1 | A line's start x-coordinate. `XX15` is the six-byte block `$4B-$50` |
| `$4C` | `Y1` | 1 | A line's start y-coordinate |
| `$4D` | `X2` | 1 | A line's end x-coordinate |
| `$4E` | `Y2` | 1 | A line's end y-coordinate |
| `$4F` | | 2 | `XX15+4` and `XX15+5`, the last two bytes of `XX15` |
| `$51` | `XX12` | 6 | A block of temporaries |
| `$57` | `K` | 4 | Temporary |
| `$5B` | `LAS` | 1 | The laser power of the current view's laser |
| `$5C` | `MSTG` | 1 | The missile's target, `$FF` for none |
| `$5D` | `DL` | 1 | The vertical sync flag, set to 30 at every vertical blank |
| `$5E` | `LSP` | 1 | The ball line heap pointer, for `LSX2` and `LSY2` |
| `$5F` | `QQ15` | 6 | The seeds of the selected system |
| `$65` | `XX18`, `K5` | 4 | Coordinates in `LL9`. `K5` holds the segment coordinates for `BLINE` |
| `$69` | `K6` | 5 | Temporary coordinates |
| `$6E` | `QQ19` | 6 | Temporary |
| `$74` | `BET2` | 2 | The sign of the pitch angle, and its opposite |
| `$76` | `DELTA` | 1 | The speed, 1 to 40 |
| `$77` | `DELT4` | 2 | The speed times 64 |
| `$79` | `U` | 1 | Temporary |
| `$7A` | `Q` | 1 | Temporary |
| `$7B` | `R` | 1 | Temporary |
| `$7C` | `S` | 1 | Temporary |
| `$7D` | `T` | 1 | Temporary |
| `$7E` | `XSAV` | 1 | The saved X register |
| `$7F` | `YSAV` | 1 | The saved Y register |
| `$80` | | 16 | Reserved for the KERNAL workspace |
| `$90` | `LSNUM` | 1 | The position in the ship line heap in `LL9` |
| `$91` | | 1 | Free (`LSNUM2` in the BBC Master version) |
| `$92` | `RAT` | 1 | The signs for the stardust's movement in the current view |
| `$93` | `RAT2` | 1 | The pitch and roll signs for moving objects and stardust |
| `$94` | `K2` | 4 | Temporary |
| `$98` | `widget` | 1 | Temporary, used to save A in `FMLTU`, `LL28` and `DVID4` |
| `$99` | | 1 | Free (`dontclip` in the BBC Master version) |
| `$9A` | `Yx2M1` | 1 | The bottom row of the space view, set by `RES2` |
| `$9B` | `messXC` | 1 | The column of the in-flight message |
| `$9C` | `newzp` | 1 | A stardust particle's delta x in `STARS2` |
| `$9D` | `INWK`, `XX1` | 33 | The current ship's data block |
| `$BE` | `XX19` | 3 | The rest of the data block: `XX19(1 0)` is the address of the ship's line heap, and `XX19+2` the ship's energy |
| `$C1` | `NEWB` | 1 | The current ship's behaviour flags |
| `$C2` | `JSTX` | 1 | The roll rate |
| `$C3` | `JSTY` | 1 | The pitch rate |
| `$C4` | `KL` | 1 | The internal key number of the key held |
| `$C5` | `KY17` | 1 | E held (E.C.M.) |
| `$C6` | `KY14` | 1 | T held (target missile) |
| `$C7` | `KY15` | 1 | U held (disarm missile) |
| `$C8` | `KY20` | 1 | P held (docking computer off) |
| `$C9` | `KY7` | 1 | A held (fire lasers) |
| `$CA` | `KY5` | 1 | X held (climb) |
| `$CB` | `KY18` | 1 | J held (in-system jump) |
| `$CC` | `KY6` | 1 | S held (dive) |
| `$CD` | `KY19` | 1 | C held (docking computer on) |
| `$CE` | `KY12` | 1 | Tab held (energy bomb) |
| `$CF` | `KY2` | 1 | Space held (speed up) |
| `$D0` | `KY16` | 1 | M held (fire missile) |
| `$D1` | `KY3` | 1 | `,` held (roll left) |
| `$D2` | `KY4` | 1 | `.` held (roll right) |
| `$D3` | `KY1` | 1 | `/` held (slow down) |
| `$D4` | `KY13` | 1 | Esc held (escape pod) |
| `$D5` | | 1 | Free (`LSX` in the BBC Master version) |
| `$D6` | `FSH` | 1 | The forward shield |
| `$D7` | `ASH` | 1 | The aft shield |
| `$D8` | `ENERGY` | 1 | The energy banks |
| `$D9` | `QQ3` | 1 | The selected system's economy, 0 to 7 |
| `$DA` | `QQ4` | 1 | The selected system's government, 0 to 7 |
| `$DB` | `QQ5` | 1 | The selected system's tech level, 0 to 14 |
| `$DC` | `QQ6` | 2 | The selected system's population, in billions times 10 |
| `$DE` | `QQ7` | 2 | The selected system's productivity, in M CR |
| `$E0` | `QQ8` | 2 | The distance to the selected system, in light years times 10 |
| `$E2` | `QQ9` | 1 | The galactic x-coordinate of the crosshairs |
| `$E3` | `QQ10` | 1 | The galactic y-coordinate of the crosshairs |
| `$E4` | `NOSTM` | 1 | The number of stardust particles: 20, or 4 in witchspace |
| `$E5` | | 7 | Free |
| `$EC` | `XX17` | 1 | Temporary: the characters to print in `BPRNT`, and the edge counter in `LL9` |
| `$ED` | `W` | 1 | Temporary |
| `$EE` | `QQ11` | 1 | The current view type, 0 for the space view |
| `$EF` | `ZZ` | 1 | Temporary, usually a distance |
| `$F0` | `XX13` | 1 | Temporary, in the line drawing |
| `$F1` | `MCNT` | 1 | The main loop counter |
| `$F2` | `TYPE` | 1 | The current ship type |
| `$F3` | `ALPHA` | 1 | The roll angle, -31 to +31 |
| `$F4` | `QQ12` | 1 | The docked flag: 0 in flight, `$FF` docked |
| `$F5` | `TGT` | 1 | The target count for explosion clouds and partial circles |
| `$F6` | `FLAG` | 1 | The first-call flag of `BLINE` |
| `$F7` | `CNT` | 1 | A loop counter |
| `$F8` | `CNT2` | 1 | The start segment of a partial circle |
| `$F9` | `STEPSZ` | 1 | The step size for circles (`STP` in the BBC Master version) |
| `$FA` | `XX4` | 1 | Temporary |
| `$FB` | `XX20` | 1 | Temporary |
| `$FC` | `X1_HI` | 1 | The ninth bit of `X1`. Bit 7 is set when that end of the line is off the screen |
| `$FD` | `X2_HI` | 1 | The ninth bit of `X2`. Bit 7 is set when that end of the line is off the screen |
| `$FE` | `KY_Y` | 1 | Y held ([ Classified ]) |
| `$FF` | | 1 | Free |

The key flags, including `KY_Y`, must all be in zero page, because `fillkl_x16` sets them using a table of one-byte addresses, `ky_addr`.

Fifteen bytes are free: `$02`, `$08-$0A`, `$91`, `$99`, `$D5`, `$E5-$EB` and `$FF`. The labels `T2`, `T3` and `T4` are still defined at `$08-$0A`, but neither version uses them.

## The X16's use of zero page

| Address | Assigned to | Normal use | Use in the port |
| --- | --- | --- | --- |
| `$00-$01` | The hardware | The RAM and ROM bank registers | The same |
| `$02-$21` | The KERNAL API | Registers `r0` to `r15`, used to pass arguments | Game variables, with `$02` free |
| `$22-$7F` | Programs | Free for any program to use | Game variables |
| `$80-$90` | The KERNAL | Workspace for the keyboard scan, `PRIMM`, `LOAD`, `SAVE` and the font routines | `$80-$8F` reserved for the KERNAL, `$90` a game variable |
| `$91-$9B` | CMDR-DOS | Workspace for file access | Game variables, with `$91` and `$99` free |
| `$9C-$A6` | DOS or BASIC | Reserved, but not used | Game variables |
| `$A7-$A8` | The audio ROM | The pointer `azp0` | Game variables |
| `$A9-$D3` | The maths library | Floating point calculations for BASIC | Game variables |
| `$D4-$FE` | BASIC | BASIC's own variables | Game variables, with `$D5` and `$E5-$EB` free |
| `$FF` | Not assigned | None | Free |

Most of these areas can be reused because the game never runs the code they are assigned to. This applies to the font routines, the maths library, BASIC, and `ym_loadpatch`, the audio ROM routine that uses `azp0`. The rest are handled as follows:

- **KERNAL workspace:** the game's interrupt handler runs the KERNAL's keyboard scan on every frame, so `$80-$8F` is reserved. No other KERNAL code runs during an interrupt.
- **CMDR-DOS:** `LOAD` and `SAVE` run only at boot and while docked. The game variables in this area are either temporary or set again before they are next used.
- **KERNAL API registers:** the only KERNAL call the game makes with an argument in these registers is `BSAVE`. The save gives it the start address in `r0` (`$02-$03`) and doesn't restore those bytes afterwards, which is harmless because `$02` is free and `$03` is part of the random number seed. The disk code also keeps the address of its command in `r14` (`$1E-$1F`), inside `XX2` and `K3`, which are temporaries for drawing ships and are set again before they are next used. The music library, ZSMKit, uses `$02-$03` as a pointer, but restores both bytes afterwards.