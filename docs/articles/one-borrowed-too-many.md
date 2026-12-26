# One borrowed too many

## Not seen from the cockpit

It seems there's another subtle bug hiding in the original code. This one was not seen in flight. It turned up in a 6502 simulator, while the Elite 0x10 code was being profiled for the time it takes to draw various ships.

It is a single missing instruction.

## Sum 3, in sign and magnitude

When we roll and pitch, [part 5 of `MVEIT`](https://elite.bbcelite.com/master/main/subroutine/mveit_part_5_of_9.html) turns the ships and the space station around us, using the four sums as detailed in [A 40-year-old bug hiding in plane sight?](hiding-in-plane-sight.md) The third is the one that matters here:

```text
3. y = K2 - beta * z
```

Elite keeps its coordinates as a sign and a magnitude, not in two's complement, so it can't simply subtract. It multiplies the magnitudes with [`MLTU2`](https://elite.bbcelite.com/master/main/subroutine/mltu2.html), then compares the signs of *y*, *z* and our pitch to decide whether the magnitudes should be added or subtracted:

```text
 EOR BET2          ; Combine y_sign with the sign of our pitch
 EOR INWK+8        ; and with z_sign, and if the result is
 BPL MV43          ; positive, jump to MV43 to subtract

 LDA P+1           ; Otherwise add: (y_hi y_lo) = K2(2 1) + P(2 1)
 ADC K2+1
 ...

.MV43

 LDA K2+1          ; Subtract: (y_hi y_lo) = K2(2 1) - P(2 1)
 SBC P+1
 ...
```

## Carry in, borrow out

On the 6502, `ADC` always adds the carry flag, and `SBC` always takes away its opposite, the borrow. So an addition usually starts with `CLC` and a subtraction with `SEC`. Neither path here has one.

The addition gets away with it. `MLTU2` builds its result by shifting `(A P+1 P)` to the right 16 times, and the last bit to fall out of `P` is a zero that its own `LSR A` put in at the start, so it always returns with the carry clear. That is exactly what `ADC` needs.

The subtraction is not so lucky. With the carry clear, `SBC` borrows one more, and *y* comes out one unit short.

The planet and the sun are not affected. [`MV40`](https://elite.bbcelite.com/master/main/subroutine/mv40.html) works out the same sum for them, with a `CLC` before its addition and a `SEC` before its subtraction.

## One unit an iteration

Whether a ship goes through `MV43` depends on the signs. With no pitch, `JSTY` sits at its mid-point of 128 and `BET2` ends up negative, so the ships that lose a unit are the ones in front of us and below, and the ones behind us and above. When we pitch, `BET2` takes the sign of the pitch, and pitching one way swaps the two pairs over. Either way, *y* is the distance above or below us, so taking a unit off its size moves the ship towards our flight plane.

It happens whether or not we are turning. Part 5 runs on every iteration, for every ship.

A space station sitting still 8,000 units in front of us and 1,000 below rises to our level in 1,000 iterations. At 20 iterations a second, that is 50 seconds, and about 7 degrees on the screen. Its planet stays put.

The original game does the same, as verified in [jsbeeb with the SNG47 image](https://bbc.xania.org/?model=Master&autoboot&disc=https://elite.bbcelite.com/versions/elite/elite-master-sng47.ssd), running the original BBC Master Elite.

A launch leaves the station straight behind us and level with our ship, so there is nothing for it to lose, and waiting after a launch shows nothing. With our speed down to 1, the slowest Elite allows, a short pitch put the station above the centre of the rear view. Once the stick was back in the middle, the station crept down to the centre line and settled there, on our flight plane.

At speed 1 we still move forwards one unit an iteration, so the station also drifts away behind us. That on its own eases it towards the middle of the view, but it can never get it there, as the station's height stays the same. Only the lost units take it all the way.

## Easy to miss

Most ships are flying and turning under their own steam, and one unit an iteration is lost among their own movement. The station doesn't move, but it is usually there to be flown at, and the drift is mixed in with the closing distance. Seeing it plainly means flying as slowly as Elite allows, with a station in front of us and below, or behind us and above, and watching for most of a minute.

## In every version

[Elite on the 6502](https://elite.bbcelite.com/) shows the same code at `MV43`, in part 5 of `MVEIT`, in the cassette, disc, 6502 Second Processor, Master and Electron versions, and in the [Commodore 64](https://elite.bbcelite.com/c64/main/subroutine/mveit_part_5_of_9.html) and [Apple II](https://elite.bbcelite.com/apple/main/subroutine/mveit_part_5_of_9.html) versions. None of them has a `SEC` there. The [NES](https://elite.bbcelite.com/nes/bank_0/subroutine/mveit_part_5_of_9.html) version has a macro for its picture hardware between the label and the subtraction, which can set the carry, so there the unit goes missing only some of the time.

## The fix

The fix is a single instruction and costs just one byte and two cycles:

```text
.MV43

 SEC               ; Set the C flag for the subtraction
 LDA K2+1
 SBC P+1
```
