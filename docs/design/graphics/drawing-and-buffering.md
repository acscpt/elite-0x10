# Drawing and buffering

The space view is double buffered, using two bitmaps in VRAM that are swapped during the vertical blank. The BBC Master version draws with EOR and erases each shape by drawing it a second time. The port does not erase individual shapes. Instead, VERA's FX unit clears the used rows of the back buffer before the next frame is drawn.

The drawing routines are in `src/x16-draw.asm`. The [memory map](../memory/x16-memory-map.md) gives the location of the buffers in VRAM, and [the screen layout](screen-layout.md) describes the layers above them.

## The frame

In flight, each pass of the main loop draws and displays one frame:

1. The main loop draws the scene into the back buffer.
2. `lasli_flush_x16` draws the laser beams.
3. `frame_present` waits until the next frame is due.
4. `frame_flip` displays the back buffer and swaps the two buffers.
5. `fx_clear_view` clears the used rows of the new back buffer.
6. `dash_refresh` updates the dashboard.

Step 1 is the main loop from the BBC Master version. Steps 2 to 6 are carried out by `mloop_seam`, which the port adds at the end of it.

The game loop is capped at 20 frames a second. Elite moves everything by a fixed amount on each pass of the main loop, so without a cap the game would run faster in empty space than in a battle near a star. `frame_present` waits until three vertical blanks have passed since the last flip, which at 60 Hz gives the 20 frames a second set by `GOV_RATE`. A frame that takes longer is displayed at the next vertical blank, and the lost time is not made up.

`frame_flip` swaps the buffers by writing a single register, `L0_TILEBASE`, which sets the bitmap displayed by layer 0. It runs just after the vertical blank interrupt, so the change takes effect during the blank and there is no tearing. It then updates `draw_buf`, so that the next frame is drawn into the other buffer.

The laser beams are drawn last, so that they appear in front of everything else, including the sun. In the BBC Master version they are drawn earlier in the frame. The order does not matter there, because EOR gives the same result whichever shape is drawn first. The port overwrites pixels instead, so anything drawn after the beams would cover them. When a laser is fired, `lasli_defer_x16` therefore stores the details of the beams, and `lasli_flush_x16` draws them once the rest of the scene is complete.

The charts and text screens do not use double buffering, and are drawn directly into the buffer being displayed. The title screen and the hyperspace, launch and hangar sequences are animated, so they do swap buffers. The title screen displays a new frame each time its ship is rotated, while hyperspace calls `frame_flip` at every vertical blank and runs at 60 frames a second.

The dashboard's instruments are sprites, and they are updated on every pass of the main loop, on every view, as the Master version does with `DIALS`. The background behind them is drawn only when the view changes.

## The two buffers

Buffer A is at `$00000` in VRAM and buffer B is at `$10000`. Each holds 320 by 240 pixels at four bits per pixel, or 160 bytes per row. The two addresses differ only in bit 16, so `draw_buf` (0 for A, 1 for B) can be used directly as that bit.

Rows 0 to 183 of each buffer hold the space view, and rows 184 to 239 hold the dashboard background. When the view changes, `ttx66_x16` clears both buffers completely and `base_paint` redraws the background in each. The clearing between frames only affects the space view, so the background stays in place until the view changes again. It uses its own palette window, which the line interrupt selects partway down the frame (see [the palette](palette.md)).

The text layer and the sprites are displayed on top of the bitmap (see [the screen layout](screen-layout.md)). Sprites are used for the viewport frame, the laser reticle, the chart cursor and most of the dashboard, including the bars, the scanner and its blips, the compass, the indicator lamps and the missile indicators.

## Clearing the buffers

The buffers are cleared using VERA's FX cache. With the 32-bit cache set to zero and cache writes enabled, each store to `VERA_DATA0` writes four bytes, or eight black pixels. A row of 160 bytes therefore takes 40 stores, or about 170 cycles.

Only the rows that have been drawn on need to be cleared. The line, pixel and sun routines record the first and last of these for each buffer (`dmin` and `dmax`), and the rows between them are known as the dirty region. After a flip, `fx_clear_view` clears the dirty region of the new back buffer, which holds the scene from two frames earlier. A Cobra covering about 100 rows takes about 17,000 cycles to clear, compared with about 31,000 for the whole view.

When the view changes, `fx_clear_full` clears all 240 rows before the dashboard background is redrawn. On the docked and F-key screens, cleared rows are filled with the terminal background instead of black. This is a pattern of alternating blue and black lines, which gives the impression of an old VT220-style CRT.

## Drawing without EOR

To erase a shape by redrawing it, the BBC Master version has to keep a record of the lines it drew, in the line heaps. The port starts each frame with a cleared buffer, so each shape is drawn only once and most of this record is not needed. These routines replace the originals:

| BBC Master | Port | Purpose |
| --- | --- | --- |
| `LOINQ` | `loinq_x16` | Draws a line using VERA's FX line mode (see [drawing lines](#drawing-lines)), after `clip_x16` has clipped it to the view |
| `LSPUT` | `lsput_x16` | Draws one edge of a ship without storing it in the line heap. It still adds 4 to `LSNUM`, so the heap size check in `LL9` limits the number of edges as before |
| `HLOIN` | `hloin_x16` | Draws a horizontal line |
| `PIX1` | `pix1_x16` | Moves a stardust particle and plots it as a single pixel, shaded by depth. The original's second plot, which erased the old position, is removed |
| `BLINE` | `bline_x16` | Draws a segment of a circle or planet, testing each new point against the 320 by 184 view. The ball line heap (`LSX2` and `LSY2`) is kept |
| `SUN` | `sun_shim`, then the Master's `SUN` | Draws the sun row by row, using two FX fills for each row: the corona in the star's colour, then the core in near-white |
| `TT15` | `tt15_x16` | Moves the chart cursor, which is sprite 0 |
| `TTX66` | `ttx66_x16` | Clears the screen. No border is drawn, because the viewport frame is made of sprites |

## Drawing lines

`loinq_x16` draws every line in the game, including the ships, planets, chart circles, hyperspace streaks, launch tube and hangar.

In FX line mode, VERA works out the position of each pixel in hardware. `ADDR1` advances one pixel along the line's major axis with every write. The slope, a 9-bit fraction in `FX_X_INCR`, is added to a running total at the same time, and whenever that total overflows, the line also moves one pixel along its minor axis, by the increment set in `ADDR0`. Once the registers are set up, each pixel takes a single store to `VERA_DATA1`.

Setting up a line involves finding its colour, extending the dirty region to include it, calculating the deltas, octant and slope, and setting the two addresses. The colour is held as a byte with the palette slot repeated in both nibbles, because each byte of the bitmap holds two pixels and VERA writes only the nibble for the pixel being drawn. The byte is kept in `lcol_b` and reused if the next line is the same colour.

The slope is the line's length along the minor axis divided by its length along the major axis, and ranges from 0 for a horizontal or vertical line to 1.0 for a diagonal. The processor has no divide instruction, so the slope is found in one of two ways. Where the major axis is under 20 pixels (`SLOPE_MAJ`), as it is for most of the lines in ships and planets, the slope is read from a table, `slope_tab`. For longer lines, `fx_slope` uses VERA's FX multiplier to multiply the minor axis by the reciprocal of the major axis. Both methods round to the nearest fraction, so every line finishes exactly on its end point.

Line mode must be enabled before the slope is written. Writing `FX_X_INCR_H` resets the running total to half a pixel, but only when line mode is already on. Writing the slope first would leave the remainder from the previous line in place, and a nearly horizontal line could then move one row past its end. The extra pixel could fall outside the dirty region, and would then not be cleared and stay on the screen.

The view is 320 pixels wide, so x-coordinates need nine bits. The ninth bits are held in two zero page variables, `X1_HI` and `X2_HI`. Both are cleared after each line is drawn, so that the original BBC Master code, which sets only the low bytes, can still be used. Bit 7 is set in either variable to mark that end of the line as off the screen. The horizontal length of a line must still fit in one byte, so routines that can produce longer lines split them (see [the 320 widescreen view](320-widescreen-view.md)).

An interrupt can occur while a line is being drawn, so the VERA registers used for drawing must not be disturbed. These are `VERA_CTRL`, the two addresses, the data ports and the FX registers. The line interrupt that switches the palette uses none of them. The sound effects and music do write to VERA from the interrupt, so they save the registers they use, including `FX_CTRL`, and restore them afterwards.

As a safeguard, `loinq_x16` ignores any line with an end at row 184 or below, which is outside the view. Lines are already clipped before they reach this point, so this should never happen, but without the check a bug could write over the dashboard background or other data in VRAM.

## Speed

The table compares the cost of drawing a line in the two versions.

| Measure | BBC Master, 2 MHz | Port, 8 MHz |
| --- | --- | --- |
| Setting a line up | about 200 cycles | about 335 cycles |
| Drawing a pixel of a line | about 30 to 35 cycles: an `EOR (SC),Y` and an `STA (SC),Y` into screen memory, and the slope's step | 9 cycles: one store, as VERA calculates the position |
| Erasing a line | the same again, as the line is drawn a second time | no cost per line: the dirty region is cleared at about 170 cycles a row |

Setting up a line takes longer in the port, because it has to write VERA's registers and update the dirty region. Lines are also short, averaging about 14 pixels with ships and a planet in view, so the set-up accounts for most of the cost: about 335 cycles, compared with about 125 for the pixels. This is why the slope of a short line is read from a table, which takes 55 cycles compared with 207 for the multiplication.

Erasing lines by redrawing them would be slower on the X16. VERA has no EOR mode, so the processor would have to read, modify and write each pixel through VERA's data ports. Each line would also have to be set up a second time, which is the larger part of its cost.

Clearing the buffer is only practical because of VERA's cache writes. With ordinary stores, clearing all 38,400 bytes takes 346,233 cycles, or 2.6 frames at 60 Hz. With cache writes it takes 39,919 cycles, less than a third of a frame.

### A busy scene

The `furball` scene from [the flight loop profile](../../profiling/flight-loop.md) has a planet and six ships at close range, and draws 108 lines per frame.

| | BBC Master | Port |
| --- | --- | --- |
| Each line | about 630 cycles to draw, and the same to erase | 461 cycles to draw |
| Clearing | none | 30,508 cycles, as the ships fill the view |
| Drawing per frame | about 137,000 cycles | about 80,400 cycles |
| Drawing time per frame | about 68 ms | about 10 ms |

Drawing every line twice in the port would take about 100,000 cycles per frame, even at 9 cycles a pixel, compared with 80,400 for drawing once and clearing the buffer.