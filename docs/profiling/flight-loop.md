# Profiling the flight loop

The flight loop is the part of the game that runs once a frame in space and is the _hot-path_. It moves and draws the major game components - the ships, the planet and the sun, as well as move and draw the stardust, and update the dashboard and reads the key state.

The original Elite is constrained by memory footprint and whilst there are well documented optimisations and tricks some processes are left procedural.

With the Commander X16 there is more room for further improvements, especially as the cycle budget is better with a higher clocked 6502 processor and a VERA graphics adapter there have been many enhancements that in turn take additional cycles along with one of the goals of having a consistent framerate and double buffering for enhanced drawing resulting in additional work per drawing frame.

The game was profiled in the emulator in various _scenes_ to get a baseline before deciding which improvements to make.

* **Before** is the port with the original game's routines as translated but after implementation of enhanced drawing to double buffering and other drawing enhancements along with its own interrupt-driven keyboard and sound handling.

* **After** is after code was changed.

## The frame budget

The frame is constrained by the following:

* **The X16 runs at 8 MHz.** - The VERA draws 525 lines of 800 pixels at 25 MHz (this is independent of game resolution), so a vertical blank comes every 134,400 processor cycles, about 60 times a second.

* **The game shows each frame for at least three vertical blanks** - The game loop, if left free running, would run as fast as the buffers can be drawn. This is how the original ran and in a quiescent scene a smoother rate was observed compared to a busy scene giving rise to the classic slow-down experience.

  The target is to clamp the loop for the port at constant 20 frames a second  as otherwise flying would be extremely difficult to control with hyper-reactive controls.

  At 20 fps this is still a significant margin above the original with the loop needing three blanks' worth of cycles, otherwise it must wait for the fourth if missed, dropping the frame rate to 15 frames a second.

* **Three blanks are 403,200 cycles.** The game's own interrupt handler takes 6,000 to 12,000 of the loop and by necessity must complete timeously. This effectively leaves 391,000 to 397,000 for the loop's own work.

## The result

The following table shows selected scenes with the cycle counts before and after along with their contributors. VBLANKs before and after are also shown.

| Scene | Before | After | Saved | Share | VBLANKs a loop, before and after | The three largest parts of the saving |
| :---: | :---: | :---: | :---: | :---: | :---: | --- |
| `launch` | 194,195 | 144,522 | 49,673 | 25.6% | 3.0 to 3.0 | Clipping 18,630, in `CLIP` and `clip_oc`; lines 12,282, in `fx_slope` and `LOINQ`; planet 6,621, in `FMLTU` and `PLS22` |
| `launch`, turning | 194,473 | 149,037 | 45,436 | 23.4% | 3.0 to 3.0 | Clipping 16,525, in `CLIP` and `clip_oc`; lines 12,309, in `fx_slope` and `LOINQ`; planet 6,731, in `FMLTU` and `PLS22` |
| `thargoids` | 239,750 | 181,404 | 58,346 | 24.3% | 3.0 to 3.0 | Clipping 18,630, in `CLIP` and `clip_oc`; lines 12,282, in `fx_slope` and `LOINQ`; movement 10,221, in `MLTU2`, `MULT1` and `MULT3` |
| `thargoids`, turning | 267,356 | 208,258 | 59,098 | 22.1% | 3.0 to 3.0 | Clipping 16,381, in `CLIP` and `clip_oc`; movement 12,536, in `MLTU2`, `MULT1` and `MULT3`; lines 12,309, in `fx_slope` and `LOINQ` |
| `furball` | **438,213** | 346,083 | 92,130 | 21.0% | 4.0 to 3.0 | Clipping 28,214, in `CLIP` and `clip_oc`; lines 19,633, in `fx_slope` and `LOINQ`; face test 16,808, in `LL51` and `LL38` |
| `furball`, turning | **440,832** | 362,204 | 78,628 | 17.8% | 4.0 to 3.0 | Clipping 23,017, in `CLIP` and `clip_oc`; lines 16,658, in `fx_slope` and `LOINQ`; movement 12,865, in `MLTU2`, `MULT1` and `MULT3` |
| `sun` | 368,657 | 265,498 | 103,159 | 28.0% | 3.0 to 3.0 | Sun 92,377, in `sun_span`; stardust 5,736, in `MLS1` and `MU11`; keyboard 4,689, in `fillkl_x16` |
| `sun`, turning | 366,450 | 263,454 | 102,996 | 28.1% | 3.0 to 3.0 | Sun 90,069, in `sun_span`; keyboard 4,444, in `fillkl_x16`; stardust 4,345, in `MLS1` and `MU11` |
| `sun-far` | 220,059 | 163,250 | 56,809 | 25.8% | 3.0 to 3.0 | Sun 45,941, in `sun_span`; stardust 5,788, in `MLS1` and `MU11`; keyboard 4,689, in `fillkl_x16` |
| `sun-far`, turning | 224,263 | 165,918 | 58,345 | 26.0% | 3.0 to 3.0 | Sun 45,354, in `sun_span`; keyboard 4,444, in `fillkl_x16`; stardust 4,376, in `MLS1` and `MU11` |
| `sun-dive` | **394,001** | 290,589 | 103,412 | 26.2% | 3.3 to 3.0 | Sun 92,630, in `sun_span`; stardust 5,736, in `MLS1` and `MU11`; keyboard 4,689, in `fillkl_x16` |
| `sun-dive`, turning | **400,959** | 294,845 | 106,114 | 26.5% | 3.8 to 3.0 | Sun 93,175, in `sun_span`; keyboard 4,444, in `fillkl_x16`; stardust 4,361, in `MLS1` and `MU11` |
| `sun-close` | 273,621 | 241,975 | 31,646 | 11.6% | 3.0 to 3.0 | Sun 20,863, in `sun_span`; stardust 5,736, in `MLS1` and `MU11`; keyboard 4,689, in `fillkl_x16` |
| `sun-close`, turning | 279,969 | 246,171 | 33,798 | 12.1% | 3.0 to 3.0 | Sun 20,863, in `sun_span`; keyboard 4,444, in `fillkl_x16`; stardust 4,359, in `MLS1` and `MU11` |

* **The furball**, the busiest scene, took four vertical blanks on every loop, 15 frames a second, and now takes three.

* **The sun dive** took a fourth blank on three loops in ten in straight flight and on four in five while turning. It now takes three on every loop.

* **Every scene** does 18% to 28% less work, apart from the sun close up at 12%. Close up, the sun covers the whole view and more of its cost goes on finding each row's edges.

### What does this buy us?

Whilst the majority of scenes tested to a steady 3 VBLANK clamp and constant 20 fps, some of the scenes would drop to 4 VBLANKs and 15 fps.

The goal was to be consistent no matter what. The additional benefit though is there are more cycles now available for additional work per loop should _they be needed_.

## Where the saving came from

The following table shows the savings in cycles per loop per functional area summarised above. A '-' indicates negligible (< 50 cycles).

| Scene | Sun | Planet | Lines | Clipping | Face test | Stardust | Movement | Keyboard | Other | Total |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `launch` | - | 6,621 | 12,282 | 18,630 | - | 5,730 | 1,519 | 4,689 | 199 | 49,673 |
| `launch`, turning | - | 6,731 | 12,309 | 16,525 | - | 4,135 | 1,437 | 4,444 | -150 | 45,436 |
| `thargoids` | - | 6,621 | 12,282 | 18,630 | - | 5,674 | 10,221 | 4,689 | 226 | 58,346 |
| `thargoids`, turning | - | 6,731 | 12,309 | 16,381 | 2,071 | 4,360 | 12,536 | 4,444 | 266 | 59,098 |
| `furball` | - | 6,621 | 19,633 | 28,214 | 16,808 | 5,707 | 10,114 | 4,689 | 344 | 92,130 |
| `furball`, turning | - | 6,731 | 16,658 | 23,017 | 12,835 | 4,451 | 12,865 | 4,444 | -2,373 | 78,628 |
| `sun` | 92,377 | - | - | - | - | 5,736 | 192 | 4,689 | 156 | 103,159 |
| `sun`, turning | 90,069 | - | - | - | - | 4,345 | 3,828 | 4,444 | 302 | 102,996 |
| `sun-far` | 45,941 | - | - | - | - | 5,788 | 192 | 4,689 | 192 | 56,809 |
| `sun-far`, turning | 45,354 | - | - | - | - | 4,376 | 3,831 | 4,444 | 332 | 58,345 |
| `sun-dive` | 92,630 | - | - | - | - | 5,736 | 192 | 4,689 | 157 | 103,412 |
| `sun-dive`, turning | 93,175 | - | - | - | - | 4,361 | 3,824 | 4,444 | 301 | 106,114 |
| `sun-close` | 20,863 | - | - | - | - | 5,736 | 192 | 4,689 | 157 | 31,646 |
| `sun-close`, turning | 20,863 | - | - | - | - | 4,359 | 3,824 | 4,444 | 301 | 33,798 |

* **In `launch` and in `thargoids` flown straight** the only lines on screen are the planet's, as the Thargoids are far enough off to be dots. The lines and clipping columns there are the planet's.

* **Movement in the Thargoid scenes** is mostly the ships' own rotation. In the sun scenes it is the turn of the sun and the planet as we roll and pitch.

* **The negative figures under Other** come from two turning scenes that played out differently on the two builds - a test artefact.

## The changes, part by part

This table details at a high level what changed.

| Part | What changed | Routines, before and after |
| --- | --- | --- |
| Sun, in `sun-dive` | Each row's span goes to the screen four pixels at a time through the VERA's cache, with one store through the nibble mask for the group at each end. A span at the peak of the dive takes 308 cycles, where it took 576. | `sun_span` 174,136 to 105,630. `sun_nib2` 22,169 and `sun_nib` 1,212 to none. |
| Planet, in `launch` | The products for the circle and the meridians are worked out in line, and the logarithm of the radius, and of the four parts of an ellipse's axes, is looked up once a curve. The planet's sine and arctan tables sit in low memory, so drawing the planet maps no memory bank. | `FMLTU` 9,925 and `FMLTU2` 924 to none. `PLS22_body` 7,655 to `PLS22` 9,962, the same code with no bank switch in front of it and the products in it. `CIRCLE2_body` 3,251 to 5,452, with its products now in it. |
| Lines, in `furball` | A short line, one whose longer side is 2 to 19 pixels, takes its slope from a table in 55 cycles, where the tests, the call and the division took 207. Every line also skips setting its colour when it has the colour of the line before, takes the band of rows the frame clear will wipe from the subtraction that finds its height, and builds its octant in a register. A line takes 460 cycles, where it took 516. | `fx_slope` 16,122 to 1,255. `LOINQ` 52,368 to 48,643. `LOIN` 1,040 to none. |
| Clipping, in `furball` | The clipper accepts a line with both ends in view as soon as it has read the four coordinates, in 78 cycles where the full clip took 252. A segment of the planet's circle or meridians that is in view is drawn without calling the clipper at all, and one with both ends off the same side is dropped without it. The clipper's multiply now comes from the table of quarter squares and its divide is a long division a byte at a time, 87 and 222 cycles a call where they took 368 and 1,086. | `CLIP` 22,952 to 9,659. `clip_oc` 11,435 to 3,112. `clip_div` 5,756 to 1,057. `clip_mul` 2,248 to 232, with the new `clip_m8` at 300. |
| Face test, in `furball` | `LL51` is the dot product that decides which faces of a ship are visible. It now works its nine products out in line, looking up the logarithms of the three numbers it multiplies by once a call, and adds them with `LL38` in line. A call takes 727 cycles, where it took 1,009. | `LL51` 25,386 to 43,466, with the products and `LL38` now in it. `FMLTU` 24,537, `LL38` 9,115 and `MU3` 1,235 to none. |
| Stardust, in `launch` | The multiplies use a table of quarter squares, n squared over 4 for n from -255 to 510, so a product is two lookups and a subtraction. `MU11` takes 63 cycles a call, where it took 108. `MULTS`, which `MLS1` runs into, takes 79 where it took 111, and 45 when the multiplier is 0. | `MLS1` 6,582 to 2,778. `MU11` 4,253 to none, as its work now counts under `MULTU`, which went from 200 to 2,595. |
| Movement, in `thargoids` and in `sun` turning | The rotations use the same table. `MLTU2` is two products that share their lookups, at 120 cycles a call where it took 349, and 25 when the multiplier is 0, which is every call in straight flight. `MULT1` takes 83 where it took 129. `MULT3`, which turns the planet and the sun as we roll and pitch, takes 165 where it took 569. The planet also turns about its own axes by a smaller step at the end of `MV40`, in place of its calls of `MVS5`. That one changes what the game does, as the planet now turns at a quarter of its old rate, and it costs about what the calls of `MVS5` did. | `MLTU2` 9,812 to 700, `MULT1` 4,851 to 4,080, `MVS5` 4,959 to 3,537 and `MV40` 223 to 1,624, in `thargoids`. `MULT3` 4,542 to 1,300, in `sun` turning. |
| Keyboard, in every scene | The scan copies the held keys once, sets the 17 flight key flags from a table, and finds the key being pressed by searching back from the end until it meets a held key. The keyboard's whole share of the loop is 1,111 cycles, where it was 5,800. | `test_keynum_held` 3,094 and the scan loop 2,433 to none. `fillkl_x16` about 1,070. |

Every table these changes read by an index sits within one page of memory, so an indexed read costs the same for every entry. The tables are the quarter squares at `$9600`-`$9BFF`, the original's three log tables at `$9C00`-`$9EFF`, and the line and planet tables in the low block at `$0400`-`$07FF`.

## How we counted the cycles

* **The emulator writes an instruction trace** of the release build from the first flight loop on, and the profiler reads it as it comes. It costs each instruction at its cycles in the 65C02's timing table, adding one for a branch taken and one for a page crossed by a branch or an indexed read. Three opcodes are costed the way the emulator counts them.

* **Interrupts and the waits for the vertical blank are counted apart.** An interrupt runs from its entry to its `RTI`, and the game waits for the blank in two loops of its own. The rest is the work. The three add up to a whole number of vertical blanks a loop, which checks the count.

* **Every run starts the same way.** It sets the random number seeds, the 21 stardust particles and the keyboard to the same values, then builds the scene with the game's own routines and by writing positions into the ship data blocks. `GTHG` adds a Thargoid with its Thargons, and `KS4` puts the sun in the station's place. The scenes are these.

  * `launch` is the ship as launched, with the planet ahead and the station behind.

  * `thargoids` adds three Thargoids and their Thargons, at a distance.

  * `furball` brings the same six ships in close ahead.

  * `sun`, `sun-far`, `sun-dive` and `sun-close` put the sun dead ahead with a radius of 96, 48, 146 and 205 pixels, and the planet far behind. In the dive every row is filled twice, the corona and then the core. Close up, every row spans the view.

* **A run settles for 40 loops and is then read for 40.** A turning run holds the roll key from the start and holds the dive and climb keys in turn, changing every nine loops. The roll rate climbs to its maximum while the pitch swings either side of level.

* **A profile lists every routine twice**, once with its own cycles and once with everything run while it is on the call stack, with its calls a loop.

* **The split by part names each part by its routines.** These are the sun's fill routines for the sun, `PL9` for the planet, `LOIN` and `LOINQ` for lines, `CLIP` for clipping, `LL51` for the face test, `LL9` for the rest of the ships, `MVEIT` for movement, `STARS` for the stardust, the scan's routines for the keyboard, the frame clear, and the dashboard's routines. Each cycle goes to the innermost of these on the call stack. Code reached by a jump, not a call, belongs to the routine it sits in, and any routine that code calls takes its part.

* **A build profiles the same on every run**, to within a cycle a loop, because the trace is the processor's own and every run starts the same way. We profiled the before build again for this page, and every figure matched the one first recorded for it.

## Limits

* **Turning scenes stop comparing like for like after a change to the planet.** The original's `MV40`, which turns the planet as we roll and pitch, adds the byte `K2` into the planet's position, and nothing in `MV40` sets that byte. It holds whatever the planet's last ellipse left there. That is the original's own behaviour and harmless in play. But the low byte of the planet's position seeds the random numbers on every loop, so once the player turns, a change to how the planet is drawn or turned gives other random numbers. The scene then plays out another way, with ships spawning and moving differently. The turning `furball` and `launch` after the planet's slower turn are two such cases, which is where the negative figures under Other come from. Scenes flown straight compare like for like after every change.

* **Seven scenes are a sample.** We chose them to load each costly part in turn: the planet, the ships' lines and faces, and the sun's fill. Play covers far more ground. The scenes are repeatable, so they show what a change saves, but not the frame rate in every situation.
