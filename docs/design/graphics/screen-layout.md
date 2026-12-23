# The screen layout

The game runs at 320 by 240 pixels, which VERA doubles in both directions to fill a 640 by 480 display. The screen is made up of VERA's two layers and its sprites. Layer 0 is a bitmap, used for the space view and the dashboard background. Layer 1 is a tile layer, used for all the text. Sprites are used for the viewport frame, the laser reticle, and all of the dashboard's dials, indicators and lamps, including the scanner and its blips.

See also [drawing and buffering](drawing-and-buffering.md), [the palette](palette.md) and the [memory map](../memory/x16-memory-map.md).

## The layers

The layers are listed here from front to back:

| Layer | Mode | Contents |
| --- | --- | --- |
| Sprites in front of the text | Four bits per pixel | The chart cursor, the Trumbles, the laser reticle, and the scanner blips above the plane |
| Layer 1 | Tiles of 8 by 8 pixels at one bit per pixel, in a map of 64 by 32 | All the text |
| Sprites between the layers | Four bits per pixel | The viewport frame, the dashboard's sprites, and the scanner blips below the plane |
| Layer 0 | Bitmap of 320 by 240 at four bits per pixel, in two buffers | Rows 0 to 183: the space view, charts and text screens. Rows 184 to 239: the dashboard background |
| Background | Palette entry 0 | Shown wherever layer 0 has a pixel of index 0: the backdrop of the whole screen (see [the palette](palette.md#what-each-system-changes)) |

There is no text over the dashboard, so the depth of a dashboard sprite only decides how it overlaps the others. At the same depth, the lower-numbered sprite is in front, which is how a blip below the plane passes behind the scanner. The sprites are listed in [the sprites](#the-sprites).

## The rows

The BBC Master version uses 248 rows, with 192 for the view and 56 for the dashboard. The port has only 240. The dashboard keeps its full 56 rows, so that the scanner and compass keep their shape, and the view is reduced by eight rows to 184 (`VIEW_ROWS`).

The view occupies rows 0 to 183. It is cropped without any scaling, so planets stay round. `YCENTRE` is 92, half of 184, which puts the centre of the projection in the middle of the view. The dashboard background occupies rows 184 to 239 and uses its own palette window.

## The columns

`ttx66_x16` sets the horizontal layout when the view changes, according to the view type in `QQ11`. It sets the left margin of the bitmap (`view_xbyte`), the column where the text starts (`text_xcell`) and the width used for justified text (`text_jw`).

| Views | Bitmap | Text |
| --- | --- | --- |
| The space view | Full width, 320 pixels | 32 columns, centred, so that messages are centred on pixel 160 |
| The six trading and data screens | Full width, 320 pixels | 40 columns, justified to 38 |
| The charts, and the ship screens of the title and death | 256 pixels wide, as on the BBC Master, centred with 32-pixel margins | 32 columns, centred |
| The Constrictor's briefing | 256 pixels wide, as above, around the ship | 40 columns, justified to 38 |

The space view is wider than in the BBC Master version but is drawn at the same scale. The projection is the same, with its centre moved from pixel 128 to pixel 160. Ships and planets therefore keep their size and shape, and more of the scene is visible on either side. The drawing routines use nine-bit x-coordinates to cover the extra width (see [the 320 widescreen view](320-widescreen-view.md)).

The disk screens can keep the narrow 256-pixel layout, whatever the view type, by setting `nar_force` before the view changes.

## The dashboard

The dashboard is shown on every view. Its background is an image held in banked memory, which `base_paint` copies into rows 184 to 239 of both buffers when the view changes. It uses palette window 15, which is selected by the line interrupt.

The dials, lamps, missile indicators, compass and scanner are all sprites, and `dash_refresh` updates them on every pass of the main loop.

Each blip on the scanner has a stalk, which shows how far the object is above or below the plane of the player's ship. There are 32 stalk images of different lengths, and the one closest to the required height is used. The blips are also depth cued: those above the plane appear in front of the scanner, and those below it appear behind.

## The sprites

| Sprites | Use |
| --- | --- |
| 0 | The chart cursor |
| 4 to 7 | The missile indicators |
| 9 to 12 | The bars of the left column: FS, AS, FU and LT |
| 13 to 15, 37, 39 and 53 | The lamps: C, A, E, S, D and M |
| 26 and 27 | The scanner: the left half, and the same image mirrored for the right |
| 28 | The compass crosshairs |
| 29 | The compass ball |
| 30 to 34 | The bars of the right column: SP and E1 to E4 |
| 35 and 36 | The dashboard labels and detents |
| 38 | The missile icon |
| 40 and 41 | The divider and the compass box |
| 42 | The scanner label shown when the scanner is zoomed in |
| 54 to 64 | The viewport frame, at the edges of the screen: five sprites of 64 by 8 across the top, and three of 8 by 64 down each side |
| 71 to 100 | The Trumbles |
| 101 | The laser reticle |
| 102 to 112 | The scanner blips |

Where two sprites at the same depth overlap, VERA displays the lower-numbered one in front. The Trumbles therefore appear in front of the laser reticle and the scanner blips.

## The text

```mermaid
flowchart LR
  tt27["TT27<br/>the standard tokens"] --> tt26["TT26<br/>a character at a time"]
  detok["DETOK, DETOK3<br/>the extended tokens"] --> tt26
  tt26 --> chpr["CHPR<br/>control codes and the cursor"]
  bprnt["BPRNT<br/>numbers"] --> chpr
  chpr --> plot["chpr_plot_x16<br/>a cell of layer 1"]
```

All text is printed through `CHPR`, the character printing routine from the BBC Master version. It still handles the control codes and the cursor position (`XC` and `YC`), but the part that plots the character has been replaced. In place of the original code from `RR1` up to `RR4`, `chpr_plot_x16` writes the character to a cell in layer 1, and then leaves through the original exit at `RR4`. The routines that call `CHPR` are unchanged.

Each cell is two bytes: the character code, then its colours, with the background in the high four bits and the foreground in the low four. The map starts at `$0D000` in VRAM and has 64 cells per row, so the cell for `XC` and `YC` is at `$0D000 + YC * 128 + (XC + text_xcell) * 2`. A background of 0 is transparent, so the bitmap is visible around the characters.

The font is the ISO thin character set from the X16's ROM, copied to `$1F000` in VRAM at boot by the KERNAL routine `screen_set_charset`. Its characters are in ASCII order, so the character code is also the tile number. The BBC Master version also uses the font in the machine's ROM.

The text layer is separate from the bitmap, so it is unaffected when the buffers are swapped, and text only has to be printed once. `ttx66_x16` clears the whole layer when the view changes (`text_clear_all`).

The text token tables are held in banked memory. `DETOK`, `DETOK3` and `ex` switch to the correct bank before printing, and restore the previous one afterwards.

On the terminal screens, text appears one character at a time behind a block cursor, as if it were being typed. The speed is controlled by the vertical blank (`tw_tick`).

### The colours of the text

| Text | Colour | Set by |
| --- | --- | --- |
| Body text and values | `TXT_WHITE` | `ttx66_x16`, when the view changes |
| The banner, in rows 0 and 1 | `TXT_LTCYAN` | `chpr_plot_x16`, according to the row |
| Field labels, such as `Fuel:` | `TXT_LTCYAN` | `colon_label_sweep`, which recolours the row up to the colon when one is printed. A screen can turn this off with `txt_nosweep` |
| Numbers | `TXT_YELLOW` | `bprnt_colour_shim`, which wraps `BPRNT` |
| The system description | `TXT_GREEN` | `pdesc_colour_shim`, which wraps the description routine |
| The column headers of the market and the inventory | `TXT_LTCYAN` | `tt163_colour_shim`, which wraps `TT163` |

In flight, `txt_flight_map` converts these to the flight colours: white and green become `THEME_WHITE`, cyan becomes `TEXT_C` and yellow becomes `TEXT_Y`. The hyperspace countdown is printed on row 1, so it uses the banner colour, `TEXT_C`.

## Differences from the BBC Master version

| | BBC Master | Port |
| --- | --- | --- |
| Screen mode | Changes between the view and the dashboard | The same for the whole screen; only the palette window changes |
| Space view | 256 by 192 pixels | 320 by 184 pixels |
| Text | Drawn into the screen bitmap | On its own layer, unaffected by buffer swaps |
| Dashboard | A bitmap panel with the dials drawn onto it | A background image with all active components as sprites |
