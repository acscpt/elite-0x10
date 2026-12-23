# The 320 widescreen view

The space view in the BBC Master version is 256 by 192 pixels, a ratio of 4:3. In the port it is 320 by 184, which is close to 16:9. The scale is unchanged, so ships and planets keep their size and shape, and the extra width gives a wider field of view.

See also [the screen layout](screen-layout.md) and [drawing and buffering](drawing-and-buffering.md).

## The original 256-pixel view

The view in the BBC Master version has a fixed width of 256 pixels, so an x-coordinate fits in a single byte. Much of the code is built around this:

- The centre of the projection is at (128, 96), set by `XCENTRE` and `YCENTRE`.
- A non-zero high byte means that a point is off the screen, and `LL145` clips lines to a maximum x of 255.
- `LL9` culls any ship whose x or y distance is greater than its z distance, which gives a field of view of 45 degrees on each side.
- Each row of the sun is limited to x-coordinates from 0 to 255 (`EDGES`).
- The laser beams start at fixed points on either side of x = 128.

## The ninth bit

The ninth bit of each x-coordinate is held in zero page, in `X1_HI` (`$FC`) and `X2_HI` (`$FD`), one for each end of the line. Bit 7 is set in either variable to mark that end as off the screen.

Each drawing routine combines the ninth bit with the low byte in one place:

```
lda X1_HI
lsr a       ; ninth bit into carry
lda X1
ror a       ; A = x / 2, the byte column
```

Both variables are cleared before the routine returns, so that the original code, which sets only `X1` and `X2`, can still be used.

Screens that are still 256 pixels wide are centred using a left margin of 32 pixels. The margin is held in `view_xbyte` as a number of byte columns, and is added after the x-coordinate has been converted to a column. `ttx66_x16` sets it when the view changes, and it is 0 for the space view.

The horizontal length of a line must still fit in one byte, so routines that can produce longer lines split them in two. Routines that calculate their own x-coordinates must also set the ninth bit, because without it they cannot draw beyond x = 255.

## The projection

The centre of the projection is moved to the middle of the new view, so `XCENTRE` changes from 128 to 160 and `YCENTRE` from 96 to 92. The projection itself (`PROJ`), the centre of the launch tube and the aim point of the lasers (`LASX`) are all calculated from `XCENTRE`, so they need no further changes.

The original code also uses the number 128 directly in two places, `LL69` (part of `LL9`) and `LL62`. Both are changed to 160.

## The field of view

The culling limit in `LL9` is widened in proportion to the view, so that ships near the edges are still drawn. The new view is five quarters of the original width, so `fov_cmp_x16` calculates `z + z/4` once for each ship, and `LL9` compares x and y with this instead of with z. The field of view increases from 45 to about 51 degrees on each side, and any part of a ship that falls outside the view is removed by clipping.

## Clipping

`clip_x16` replaces all of the original clipping code: `LL145`, `CLIP`, `CLIP2`, and `LL118` with its helper routines. It uses the Cohen-Sutherland algorithm to clip each line to x-coordinates from 0 to 319 and y-coordinates from 0 to 183, and returns the ninth bits with the result. Most lines have both ends inside the view, and for these it returns immediately.

The gradient is calculated to 8 bits, as in the original. Both deltas are halved until they fit in a byte, and the smaller is then divided by the larger. Each end that has to be moved takes one multiplication or division.

The original flags are still set for the routines that use them. `XX13` shows whether the second end of the line was clipped, which `BLINE` needs to know. `SWAP` is always 0, because the two ends are never exchanged.

## Other changes for the wider view

| Feature | Change in the port |
| --- | --- |
| Stardust (`STARS1`, `PIXEL2`) | `pixel2_x16` scales each particle's horizontal distance from the centre by five quarters, so that the stardust fills the view. `STARS1` replaces a particle once it is more than 127 to the left or right of the centre, compared with 120 in the original. The limit above and below is still 120 |
| The sun (`EDGES`) | `edges_x16` calculates the ends of each row in nine bits, limited to 0 to 319, and `sun_span` fills the row, using 40 stores for the full width |
| Ship dots (`SHPPT`) | `shppt_cull_x16` keeps dots with x from 256 to 319, and `shpt_put_x16` draws them using nine-bit coordinates |
| Explosions (`DOEXP`) | `exs1w_x16` keeps particles with x from 256 to 319 |
| The player's lasers (`LASLI`) | The beams start at x = 64, 80, 240 and 256, compared with 32, 48, 208 and 224 in the original. As 256 does not fit in a byte, it is stored as 255, and `lasli_colr_x16` converts it using the ninth bit |
| Enemy lasers (`LL9` part 9) | `beam_right_x16` aims beams at x = 319 instead of 255 |
| Planets and suns (`CHKON`) | `chkon_lx_x16` widens the test for the left edge, so that small planets and suns do not disappear at the original margin |
| The planet's circle (`BLINE`) | `bline_x16` tests each new point against the 320 by 184 view |
| The energy bomb's bolt | `bomb_loin_x16` scales each x-coordinate by five quarters |
| The hyperspace jump | The rays run from (160, 92) to the edges of the 320-pixel view, using tables generated by `tools/build_hyper.py` |
| Flight messages | Centred on pixel 160, four character cells to the right of the original position |

## The frame and the other screens

The viewport frame is made up of eleven sprites at the edges of the screen: five across the top, and three down each side as far as row 183. They are displayed in front of the bitmap and behind the text.

The charts are still 256 pixels wide, centred on the screen, because they use the original calculations for the grid and distances. The title and death screens also keep the original width, as do the disk screens, and the Constrictor's briefing keeps it for its ship while its text uses the full width. The trading and data screens, and the other briefings, use all 320 pixels for their text.