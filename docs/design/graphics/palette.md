# The palette

The Commander X16's VERA video chip has 256 palette entries, arranged as sixteen windows of sixteen. Each is a 12-bit colour, written as three hex digits, `RGB`, and stored as two bytes, `GB` then `0R`. The swatch sheets in `palette/` are generated directly from the colour tables the game loads.

## Sixteen colours for the view

The bitmap uses four bits per pixel, which limits each pixel to the sixteen entries of the palette window set for its layer. For the view, that is window 0. In flight, the ships, lasers, sun, planet, stardust and text all share those sixteen colours.

Sprites and the dashboard background are not restricted to window 0. The palette window is one of a sprite's attributes, so the scanner, the gauges and the reticle can each use a different palette. The dashboard background, the lower 56 rows of the screen (184 to 239), uses window 15. An interrupt switches the bitmap to that window partway down each frame, which effectively adds another fifteen colours, mostly blues.

The text layer is limited to window 0. Its tiles are one bit per pixel, with both colours taken from entries 0 to 15.

## Splitting the frame

In bitmap mode, the low four bits of `L0_HSCROLL_H` are the layer's palette offset, which selects the palette window. A line interrupt at output line 366 (`DASH_IRQLINE`) sets the offset to 15, so the rest of the frame uses window 15. The vertical blank interrupt sets it back to 0, ready for the next frame.

The screen is shown at double size, so the view's last row, 183, covers output lines 366 and 367. The offset changes about 70 to 80 cycles into line 366, which is 256 cycles long, so the rest of row 183 is drawn using window 15. This is invisible where the row is empty, because a pixel of index 0 always shows entry 0, whichever window is set.

The line interrupt handler changes only `L0_HSCROLL_H`. It does not modify `VERA_CTRL`, the address registers or the FX registers, so it can safely run in the middle of a draw routine.

## Two tables for window 0

Window 0 is used for both the flight view and the terminal F-key screens. The colours are stored in two tables, one for each, and `ttx66_x16` loads the one needed when the view changes. The flight table holds the colours for the ships, lasers, sun and planet. The screens table holds the text colours and a colour for each class of star on the charts.

`pal_regime` records which table is loaded: 0 for flight, 4 for the screens. Window 15 is rewritten at the same time by `pal_window15`.

## Window 0 in flight

The flight table defines default colours for the star, the stardust and the planet. Once it is loaded, these are replaced with colours for the current system: the star and stardust according to the star's spectral class, and the planet according to the system's economy. The station and laser colours are also set at this point. Each is described below.

![Window 0 in flight](palette/win0-flight.png)

| Slot | Name | Colour | Use |
| --- | --- | --- | --- |
| 0 | `BLACK` | `000` | Space, and the backdrop of the whole screen ([below](#what-each-system-changes)) |
| 1 | `THEME_WHITE` | `CDF` | Flight text: messages, units such as the `Cr` after an amount, and the banner rules. In the launch tube, the first run of lights and the exit slot |
| 2 | `SHIP1` | `0FF` | The lines of most ships, the escape pod, alloys and canisters, and the energy bomb's bolt |
| 3 | `SHIP2` | `99A` | The rocks, and in the safe zone the station, by government |
| 4 | `SHIP3` | `FE0` | Missiles, and the yellow in explosions |
| 5 | `SHIP4` | `3E3` | Thargoids and Thargons |
| 6 | `LASER0` | `F80` | Enemy laser fire, and flecks of explosions. In the launch tube, the second run of lights |
| 7 | `LASER1` | by laser | The first colour of the laser fitted to the view |
| 8 | `LASER2` | by laser | Its second colour |
| 9 | `STAR1` | by class | The sun's core |
| 10 | `STAR2` | by class | The sun's corona |
| 11 | `DUST1` | by class | Near stardust |
| 12 | `DUST2` | by class | Far stardust |
| 13 | `PLANET` | by economy | The whole planet: outline, meridians and crater |
| 14 | `TEXT_Y` | `FE9` | The digits of numbers in flight |
| 15 | `TEXT_C` | `48F` | The view labels and the hyperspace countdown, and the station's lines in the launch tube, the docking corridor and the bay |

### What each system changes

`sys_pal_refresh` runs on every arrival and at every change of view in space, and rewrites the entries that depend on where you are.

The star's class is derived from the system's seed. The low three bits of `QQ2+5`, one of the seed bytes, are mapped to the seven classes of the Harvard spectral classification (O, B, A, F, G, K and M), with a value of 7 treated as class F. A system's seed is fixed, which guarantees that its star is always the same.

The class selects a row of `class_pal`, which holds the star and stardust colours for entries 9 to 12. The core is near-white with a tint of the class colour, the corona is more strongly coloured, and the dust is a tinted grey, lighter for near dust than for far. Three further rows cover witchspace after a misjump and two special cases.

![Spectral classes](palette/spectral-classes.png)

| Row | Class | `STAR1` core | `STAR2` corona | `DUST1` | `DUST2` |
| --- | --- | --- | --- | --- | --- |
| 0 | O, blue | `EEF` | `48F` | `779` | `445` |
| 1 | B, blue-white | `EFF` | `6AF` | `789` | `455` |
| 2 | A, white | `FFF` | `9BE` | `777` | `444` |
| 3 | F, yellow-white | `FFE` | `CB6` | `887` | `544` |
| 4 | G, yellow | `FFE` | `E94` | `987` | `543` |
| 5 | K, orange | `FED` | `D63` | `876` | `533` |
| 6 | M, red | `FDD` | `B32` | `866` | `522` |
| 7 | Witchspace | `EDF` | `74B` | `C4F` | `72D` |
| 8 | Special | `F42` | `A10` | `A66` | `533` |
| 9 | Special | `37F` | `DCF` | `BEF` | `A8F` |

The planet's colour, entry 13, depends on the system's economy. Bit 2 of `QQ2+1`, another of the seed bytes, selects industrial or agricultural, and `pl9_colour_shim` draws the whole planet in that one colour.

In one special case, the planet's colour is also affected. `rem_hue` cycles entry 13 up through the eight colours in `rem_hues` and back down, one step every 12 vertical blanks, so the full cycle takes 3.2 seconds. The entry is not changed while the screens table is loaded, because that table uses it for K-class stars.

![The planet](palette/planet.png)

| Planet | Colour |
| --- | --- |
| Industrial | `39A` |
| Agricultural | `9D9` |
| Special, from step 0 to 7 | `900`, `A10`, `B20`, `C40`, `D50`, `E70`, `F90`, `FB0` |

Entry 3 is shared by the rocks and the station. Outside the safe zone it holds the grey used for the rocks, `99A`. Inside the zone, `stn_pal_refresh` replaces it with a shade for the station from `gov_pal`, selected by the system's government (bits 3 to 5 of `QQ2+2`). The shades run from dark grey for an anarchy to white for a corporate state. In one special case, the station is pale green, whatever the government.

The entry is updated when the view changes and when the player crosses the edge of the safe zone (`SPBLB`).

![The station by government](palette/station-gov.png)

| Government | Colour |
| --- | --- |
| Anarchy | `766` |
| Feudal | `877` |
| Multi-government | `988` |
| Dictatorship | `A99` |
| Communist | `BBB` |
| Confederacy | `CCC` |
| Democracy | `EEE` |
| Corporate State | `FFF` |
| Special | `9F9` |

The backdrop, entry 0, is normally black, but changes to deep blue (`013`), deep crimson (`201`) or faint violet (`102`) in certain special circumstances. The dashboard background is unaffected, because its art has no pixels of index 0.

### Lasers

Entries 7 and 8 hold the two colours of the laser fitted to the current view. `laser_pal_refresh` sets them when the view changes in flight, according to the laser's value: 15 for pulse, 143 for beam, 151 for military, and any other non-zero value for mining. With no laser fitted, the pulse colours are loaded but never drawn.

![Lasers and the reticle](palette/lasers.png)

| Laser | `LASER1` | `LASER2` |
| --- | --- | --- |
| Pulse | `F00` | `F66` |
| Beam | `F60` | `FC0` |
| Military | `48F` | `AEF` |
| Mining | `0C0` | `8F4` |

Each blast draws two beams, left and right, and their colours change from one blast to the next (`lasli_blast_x16`, `lasli_colr_x16`). Pulse and mining lasers use `LASER1` and `LASER2`, which swap sides with every blast. Beam and military lasers also use white (`THEME_WHITE`), and cycle through three pairs: `LASER1` and `LASER2`, then `LASER2` and white, then white and `LASER1`.

### Explosions

As in the BBC Master version, each particle in an explosion is given a random colour. On average, three in four are taken from `excol_x16`, which holds yellow, orange and yellow again (slots 4, 6 and 4), so yellow is twice as common as orange. The rest use the exploding ship's own colour (`excol_type_x16`, `EXCOL_HULL_ROLL`), so the debris from a rock includes grey and from a Thargoid, green.

### The reticle

Each laser has its own reticle shape, drawn as a sprite, and the reticle's colour can be cycled by pressing `L`. All four shapes use colour 7 of window 4 (entry 71), which no other sprite uses, so changing that one entry recolours the reticle and nothing else. `sight_col_cycle` steps it through eight colours: `CDF`, `F00`, `F60`, `48F`, `0C0`, `FE0`, `0FF` and `FFF`. The choice is not saved with the commander, so the reticle is always `CDF` when the game starts.

## Window 0 docked and on the F-key screens

The screens table holds the colours for the text, the banner rules, the wireframes and the lit terminal panel, and a colour for each class of star on the charts.

![Window 0 docked and on the F-key screens](palette/win0-screens.png)

| Slot | Name | Colour | Use |
| --- | --- | --- | --- |
| 0 | `S_BLACK` | `000` | Black |
| 1 | `S_BODY` | `DEF` | Body text (`TXT_WHITE`) |
| 2 | `S_ACCENT` | `7CF` | Headers, column headers and field labels (`TXT_LTCYAN`), and the charts' range circle and cursor |
| 3 | `S_NUM` | `FE9` | Numbers (`TXT_YELLOW`), the same yellow as in flight |
| 4 | `S_DESC` | `9D9` | The system description (`TXT_GREEN`) |
| 5 | `S_RULE` | `CCD` | The banner rules |
| 6 | `S_WIRE` | `0FF` | The ships of the title and the briefings, and the charts' crosshairs |
| 7 | `S_WHITE` | `FFF` | White, and A-class stars on the charts |
| 8 | `S_LCD` | `013` | The lit terminal's panel |
| 9 | `S_STAR_O` | `48F` | O-class stars on the charts |
| 10 | `S_STAR_B` | `6AF` | B-class stars |
| 11 | `S_STAR_F` | `CB6` | F-class stars |
| 12 | `S_STAR_G` | `E94` | G-class stars |
| 13 | `S_STAR_K` | `D63` | K-class stars |
| 14 | `S_STAR_M` | `B32` | M-class stars |
| 15 | `RT_COL_NONE` | `E99` | The route planner's "No route" |

Star colours on the charts match those seen in flight. Each star's class is derived from the same three bits of the seed, read here from `QQ15+5`, and `star_colour_tbl` maps the class to a slot. Slots 9 to 14 hold the corona colours, so a star's dot on the chart is the same colour as its corona on arrival. The exception is class A, which is shown in white.

Screens with a highlight bar (the market, GAL-TEL, equipment and the disk menu) show no stars, so `mkt_pal_set` reuses slots 13 and 14 for the bar: `36B` for its lit rows and `248` for its dark lines. The star colours are restored when the view changes, because all sixteen entries are loaded again.

## How colours are set in the Master's code

The code carried over from the BBC Master version sets a colour by storing a mode 1 or mode 2 colour byte in `COL`. The line, pixel and fill routines convert the byte's two nibbles into a logical colour, 0 to 3, and `col_map` converts that into a slot, using `pal_regime` to select the table. Logical colours 0 to 3 become slots `0, 1, 1, 2` in the flight table and `0, 5, 7, 6` in the screens table.

A byte from `$80` to `$8F` bypasses this conversion and gives the slot number directly in its low four bits. This is used for the ships (`shpcol_x16`, set from `ship_slot_tbl`), lasers (`lasli_blast_x16`), explosions (`excol_type_x16`) and enemy fire (`enemy_beam_x16`).

The colour of a line can also be overridden. `col_override` sets the colour of the next line only, while `col_force` applies to every line until it is cleared. `ttx66_x16` clears both when the view changes.

Text colours are defined as slots in the screens table: `TXT_WHITE` is 1, `TXT_LTCYAN` is 2, `TXT_YELLOW` is 3 and `TXT_GREEN` is 4. In flight, `txt_flight_map` converts them to slots in the flight table: white and green become 1, cyan becomes 15 and yellow becomes 14.

These are the colours the Master's code stores in `COL`, and the routines that store them:

| Colour | Routines |
| --- | --- |
| `CYAN` | `TT23` (three times), `TT22`, `DEATH`, `TTX66K`, `NLIN2`, `TRADEMODE`, `TT14`, `HME2`, `MT29`, `BRP`, `BOMBOFF`, `gnum`, `hyp` |
| `GREEN` | `PLANET`, `TT103`, `TT105`, `TT14`, `TT22` |
| `RED` | `LASLI`, `SUN`, `TITLE`, `TT128`, `MT26`, `dockEd`, `ee3` |
| `YELLOW` | `MESS`, `me1`, `NLIN2`, `TT22` |
| `DUST` | `FLIP`, `STARS`, `nWq` |
| `MAGENTA` | `gnum` |

## The sprite windows

Windows 1 to 14 are used by the sprites, which make up most of the dashboard: the scanner, bars, lamps, compass and missile blocks. Their colours are loaded at boot from `SPRPAL.BIN`, which `tools/build_sprvera.py` generates from the sprite artwork. Index 0 is always transparent in a sprite, so each window provides up to fifteen visible colours.

![Sprite windows 1 to 14](palette/spr-windows.png)

| Window | Entries | Holds |
| --- | --- | --- |
| 0 | 0 to 15 | The view. The chart cursor is the only sprite that uses it |
| 1 | 16 to 25 | The scanner |
| 2 | 33 to 35 | The cyan bars: the well, the lit segment and the lead |
| 3 | 48 to 57, and 59 | The greys of the divider and the compass box. Entry 59 is the grey of the viewport's frame (`DC_BORDER`), which also shows above the picture during the hyperspace jump |
| 4 | 64 to 73 | The dashboard's labels and separators in 64 to 70, the reticle in 71, and the compass ball in 72 and 73, green in front and yellow behind |
| 5 | 80 to 86 | The indicator lamps, lit and dim |
| 6 | 97 to 99 | The energy bars |
| 7 | 112 to 118 | The missile icon and blocks |
| 8 to 14 | entry 1 of each | The scanner blips, one colour per window: yellow, green, blue, red, cyan, magenta and white. `blip_scacol` maps each ship type to a window |
| 8 to 11 | entries 2 to 15 of each | The Trumbles' fur, one colourway per window: orange, blue, purple and green |
| 12 | 200 and 201 | The compass ball when it points at the sun: `FC6` in front and `A63` behind |
| 15 | 240 to 255 | The dashboard background |

## Window 15, the dashboard background

The colours in window 15 are also generated from the artwork, by `tools/build_dashbase.py`. The tool puts black first, then the blues from darkest to brightest, then the greys. Entry 240 is therefore black, entries 241 to 253 are the blues, from `001` to `049`, and entries 254 and 255 are the greys, `777` and `CCD`. `pal_window15` writes the window when the view changes.

![Window 15](palette/win15-dash.png)

## Where each entry is set

Every routine that writes the palette, and what it writes:

| Routine | Module | Sets |
| --- | --- | --- |
| `set_base_palette` | `x16-draw` | Window 0 with the flight table |
| `set_screen_palette` | `x16-screens` | Window 0 with the screens table |
| `pal_window15` | `x16-draw` | Window 15, after either table |
| `sys_pal_refresh` | `x16-draw` | Entries 0, 6 and 9 to 13 for the system, and 3 through `stn_pal_refresh` |
| `stn_pal_refresh` | `x16-draw` | Entry 3 at the edge of the safe zone |
| `laser_pal_refresh` | `x16-draw` | Entries 7 and 8 |
| `rem_hue` | `x16-missions` | Entry 13 in a special case, in the vertical blank |
| `sight_col_cycle` | `x16-dash` | Entry 71 |
| `mkt_pal_set` | `x16-market` | Entries 13 and 14 on screens with a highlight bar |
| `SPRPAL.BIN`, at boot | | Entries 16 to 239 |
