# A 40-year-old bug hiding in plane sight?

## Strange observations

About a month before release, flight testing threw up something odd. After a turning furball with four pirates, the local star had moved much closer, though it had been off screen for the whole furball.

The behaviour could not be replicated at the time because, as it turned out later, one critical condition was missing. The strangeness was noted, though, so as not to be forgotten.

Just before release day, during a launch from a space station to check a few things, the planet ahead was lined up against an edge of the view. Pitch and roll were applied together, controls buried (just because).

After about 30 seconds the planet was noticeably smaller, and after 60 seconds smaller still. Against the reference edge, it had clearly receded. A second launch did the same.

A different test followed: a jump to a quiet system (so as not to be jumped by pirates), the distant planet framed in the reticle, and zero speed. Again, pitch and roll held together made the planet visibly recede. Roll or pitch held on its own does not.

That raised a worry. Elite 0x10 shims a few things, and its maths routines are optimised to recover a lot of cycles per frame, so this could have been a side effect of the port. To cross-check, the same test was performed in [jsbeeb with the SNG47 image](https://bbc.xania.org/?model=Master&autoboot&disc=https://elite.bbcelite.com/versions/elite/elite-master-sng47.ssd), running the original BBC Master Elite.

It gave exactly the same result.

## The clue is in the comments

Elite doesn't move our ship when we roll and pitch. It turns the rest of the universe around us, and two routines do the turning: [`MV40`](https://elite.bbcelite.com/master/main/subroutine/mv40.html) for the planet and the sun, and [part 5 of `MVEIT`](https://elite.bbcelite.com/master/main/subroutine/mveit_part_5_of_9.html) for the ships and the space station. Both use the same four sums, which the comments at the top of each routine set out:

```text
1. K2 = y - alpha * x
2. z = z + beta * K2
3. y = K2 - beta * z
4. x = x + alpha * y
```

Here *x*, *y* and *z* are the object's position relative to our ship, *alpha* is our roll and *beta* is our pitch. `K2` holds the new *y* while the sums are under way.

Mark Moxon's deep dive, [Rotating the universe](https://elite.bbcelite.com/deep_dives/rotating_the_universe.html), says of these sums that "the pitch and roll calculations are done in a mixed-up order". The roll comes first, in sum 1, then the pitch, in sums 2 and 3, and then the roll again in sum 4. Each sum takes the result of the one before it, so sum 2 works out *z* from a *y* that has already been rolled, and sum 4 works out *x* from a *y* that has already been pitched.

That mixed-up order is where the bug hides.

## Counted twice, compounded every iteration

Follow *y* through the four sums. It changes twice, once for the roll in sum 1 and once for the pitch in sum 3, and each time the next sum picks it up. So sum 2 works out *z* from a *y* that carries the roll, and sum 4 works out *x* from a *y* that carries the pitch. Each of them picks up a term with both *alpha* and *beta* in it:

```text
2. z gets  - alpha * beta * x    (from the roll in y)
4. x gets  - alpha * beta * z    (from the pitch in y)
```

A real turn needs that *alpha* times *beta* only once: all of it in *z* if we roll and then pitch, all of it in *x* if we pitch and then roll, or half in each if we do both at once. Elite puts the whole of it in both, so it is counted twice.

The extra copy doesn't turn anything. It stretches space along the line we are turning about, the axis of the turn, and squeezes it across that line by half as much, so the volume stays the same. Anything near the axis is pushed away, and anything off to one side of it is pulled in. It happens on every iteration, the same whichever way we roll and pitch, so it compounds like interest.

At full roll and pitch the stretch is 0.0916% an iteration. That sounds like nothing, but it doubles the distance along the axis every 757 iterations. At 20 iterations a second, a planet on the axis is three times as far away after a minute, and a third of the size. Something at right angles to the axis comes in to 58% of its distance in the same minute.

The roll is much faster than the pitch, 31 to 8 at full rates, so the axis points nearly straight ahead, about 14 degrees off the nose. A planet in front of us lies close to it and moves steadily away, which is just what we saw.

This also explains the furball incident with sustained dual-axis manoeuvring, the star off screen but orthogonal, pulled in and suddenly looming close when it came into view.

## Why the ships keep their shape

[`MVS4`](https://elite.bbcelite.com/master/main/subroutine/mvs4.html) turns each object's orientation vectors, the directions its nose, roof and side point in, by the same roll and pitch. It does the roll in full and then the pitch, and that order drifts too, at about the same rate. But every 16 iterations [`TIDY`](https://elite.bbcelite.com/master/main/subroutine/tidy.html) makes the vectors unit length and square to each other again, "to prevent the ship from getting elongated and out of shape due to the imprecise nature of trigonometry", as the comment puts it, so the drift never gets the chance to build. Mark's [Pitching and rolling](https://elite.bbcelite.com/deep_dives/pitching_and_rolling.html) deep dive explains how `MVS4` works.

Nothing does that for positions. A position's distance is the very thing being worked out, so there is nothing to check it against, and the drift is free to grow.

## Hiding in plane sight

The same four sums, in the same order, are in every version on Mark's [comparison page for `MV40`](https://elite.bbcelite.com/compare/main/subroutine/mv40.html): the cassette, the disc, the 6502 Second Processor, the Master and the Electron. So are the [Commodore 64](https://elite.bbcelite.com/c64/main/subroutine/mv40.html), [Apple II](https://elite.bbcelite.com/apple/main/subroutine/mv40.html) and [NES](https://elite.bbcelite.com/nes/bank_0/subroutine/mv40.html) versions. When Christian Pinder ported Elite to C as Elite: The New Kind, the sums went across too, in floating point. Floating point makes no difference, as the drift is in the sums, not in the rounding.

So why has nobody noticed?

Ordinary flying keeps changing the roll and the pitch, and each change moves the axis, so the stretch along one axis is partly undone by the squeeze across the next. In the whole-number model, two minutes of random flying moved the planet by between 4% and 32%, where holding the controls moved it by more than 600%. The drift also builds up per iteration, so the faster the main loop runs, the sooner it shows. And seeing it clearly takes something few players would do: holding full roll and full pitch together for a minute, with the planet ahead.

## Two wrongs make a right

The fix is to do the same four sums in the opposite order on every other iteration:

```text
4. x = x + alpha * y
3. y = y - beta * z
2. z = z + beta * y
1. y = y - alpha * x
```

In this order *x* is worked out first, before *y* has been pitched, and *z* is worked out before *y* has been rolled, so the *alpha* times *beta* term doesn't appear at all. The original counts it twice and the mirror not at all, so over two iterations it is counted once an iteration, as a real turn needs.

The mirror errs the other way, pulling in along the axis and pushing out across it by the same amounts, and two iterations together no longer drift.

The order has to change once a main game loop iteration so that the planet, the sun, the ships and the station all use the same order on any one iteration. Bit 0 of `MCNT`, the main loop counter, does the job.

In a model of the game's own whole-number sums, with full roll and pitch held, the original order pushes the planet out to 3.8 times its starting distance in 1,500 iterations, about 75 seconds at 20 iterations a second. With the two orders alternating, it ends where it started, to within 0.04%.

![The planet's distance over 1,500 iterations with full roll and pitch held: the original order climbs from 40,000 to 152,749, while the alternating order stays at 40,000](hiding-in-plane-sight.png)

## How Elite 0x10 does it

Elite 0x10 leaves the original's sums in `MV40` and `MVEIT` exactly as they are, and puts a small hook in front of each:

```text
LDA MCNT          ; If bit 0 of the main loop counter is clear,
LSR A             ; jump to same to do the sums as the original
BCC same          ; does

JSR mirror        ; Otherwise do them in the opposite order and
JMP done          ; jump past the original's

.same
```

The hook is a macro, so the assembler writes the same five instructions into both routines, each with its own mirror and the place where it carries on. On even iterations the original's sums run as they always have, and on odd ones the mirror runs instead.

The two mirrors are written out in full, as the originals are, with the game's own multiplication and addition routines and the same inputs, so the only thing that changes is the order. They are in [`src/x16-move.asm`](https://github.com/acscpt/elite-0x10/blob/develop/src/x16-move.asm).

The fix costs 284 bytes, and on average 35 cycles an iteration for each ship and 30 for the planet or the sun.

A test runs the real routines from the built game in a 6502 simulator and checks them against the whole-number model. Over two minutes of held, reversed and random flying, the planet's distance stays within 1%, where the original order drifts by more than 500%. In the game, the planet no longer recedes with roll and pitch held.

The same fix can be applied to the original BBC source with BeebAsm.

## An open question

Was the mixed-up order deliberate? The deep dive calls it "a pretty hard-to-follow variation on the classic Minsky equations". The Minsky trick keeps a single turn on a closed ellipse rather than letting it spiral outwards, and for a roll or a pitch on its own, the order does just that. It is only with both at once that their shared part is counted twice. Only Ian Bell and David Braben know whether that was ever tried.

## Appendix: the maths

These figures are worked in exact arithmetic, with `a` the roll and `b` the pitch in radians. At full rates `a` is 31/256 and `b` is 8/256. The figures in the body that come from the whole-number model are marked as such there.

**One iteration.** The four sums, written as one step, come to:

```text
x' = (1 - a^2 (1 - b^2)) x  +  a (1 - b^2) y  -  a b z
y' =      -a (1 - b^2)  x  +    (1 - b^2) y  -    b z
z' =               -a b x  +            b y  +      z
```

Each sum is a shear, which keeps volumes the same, so the step's determinant is 1.

**Counted twice.** The `-a b` appears twice, in the top right and the bottom left. An exact turn by both angles at once has `-a b / 2` in each of those places, to second order. Rolling and then pitching puts all of it in the bottom left, and pitching and then rolling puts all of it in the top right. Elite's order puts the whole of it in both.

**The stretch.** The step's characteristic polynomial is `p(L) = L^3 - t L^2 + s L - 1`, with:

```text
t = 3 - a^2 - b^2 + a^2 b^2        (the trace)
s = 3 - a^2 - b^2                  (the sum of the 2 x 2 principal minors)
```

So `p(1) = s - t = -a^2 b^2`. That is below zero whenever we roll and pitch together, so there is a real eigenvalue above 1. With `p'(1)` close to `a^2 + b^2`, it is:

```text
L = 1 + (a b)^2 / (a^2 + b^2)       (to the first order)
```

Its eigenvector is the axis of the turn. As the determinant is 1, the other two eigenvalues are a little under 1, which is the squeeze across the axis. At full rates `L` is 1.000916, which doubles a distance along the axis every 757 iterations.

**The mirror.** A shear is undone by the same shear with the opposite sign, so the mirror `R` is the inverse of the original `F` turning the other way: `R(a, b) = F(-a, -b)^-1`. One iteration of each makes the eight shears a palindrome, so undoing the pair is the same as running it with the turn reversed. A step like that cannot stretch one way without stretching back, and its eigenvalues all have size 1.

**The sizes of the eigenvalues at full rates:**

| Step | Sizes of the eigenvalues |
|---|---|
| The original, one iteration | 1.000916, 0.999542, 0.999542 |
| The mirror, one iteration | 0.999084, 1.000458, 1.000458 |
| The two together | 1.000000, 1.000000, 1.000000 |
| `MVS4`, one iteration | 0.999084, 1.000458, 1.000458 |
