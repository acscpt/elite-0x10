# ![elite 0x10: BBC Master Elite for the Commander X16](docs/images/elite-0x10-banner-wide.png)

[![Release](https://img.shields.io/github/v/release/acscpt/elite-0x10)](https://github.com/acscpt/elite-0x10/releases/tag/v1.0) [![Downloads](https://img.shields.io/github/downloads/acscpt/elite-0x10/v1.0/elite-0x10-1.0.zip?label=downloads&displayAssetName=false)](https://github.com/acscpt/elite-0x10/releases/tag/v1.0)

<table><tr><td width="2000">
  <ol><li>This is a <b>fan-made, free and non-commercial</b> homage to the original Elite.</li>
  <li>All original rights remain with their respective owners: see the <a href="#acknowledgements">Acknowledgements</a>.</li></ol>
</td></tr></table>

A port of the [**BBC Master Elite**](https://github.com/markmoxon/elite-source-code-bbc-master) for the Commander X16. The original 1986 Acornsoft game logic - the flight model, the AI, the trading, the missions, the whole galaxy - all runs as is (with some minor bug fixes; see [Articles](docs/articles/README.md) for more information), with enhancements for the Commander X16.

<p align="center">
  <img src="docs/images/intro.png" width="60%" alt="The title screen">
</p>

> *"Quite possibly the best 8-bit version of Elite, ever"*
>
> anonymous

<p align="center">
  <img src="docs/images/sun.png" width="30%" alt="A sun in the space view">
  <img src="docs/images/furball.png" width="30%" alt="A furball">
  <img src="docs/images/station.png" width="30%" alt="A space station">
</p>
<p align="center">
  <img src="docs/images/market.png" width="30%" alt="The market screen">
  <img src="docs/images/system_data.png" width="30%" alt="The system data screen">
  <img src="docs/images/chart.png" width="30%" alt="The galactic chart">
</p>

## Enhancements and new features

### Core engine

- **Full double buffering** for a flicker-free space view with no tearing.
  
- **Enhanced drawing** using the VERA's hardware acceleration for a high, constant frame rate.

- **Smooth, even motion** from a fixed, vsync-paced tick rate: the same pace in a furball near a star as in open space.

- **Multi-layer hardware compositing** draws the space view, the text and the sprites on separate VERA layers, with the FX line accelerators doing the heavy lifting.

- **Palettes** are dynamic, changing with the system, its economy and its government.
  
- **Optimised memory** - non-flight-path code is moved out of low RAM, and banked RAM is used for enhancements and new features.

### Space view

- **Full 320-pixel-wide view** - the space view spans the whole screen. Go beyond 8 bits and experience **Elite 0x10** in full widescreen **9-bit** vision.

- **Enhanced colour** with sixteen colours from a dynamic palette.

- **Spectral star classes** - every system has its own true [Harvard stellar classification](https://www.britannica.com/science/stellar-classification) colour, determined from its seed.

- **Stars burn bright** - every star has a burning corona, tuned to its spectral class, and if you know where to look, there is even an exotic remnant.
  
- **Space dust** - the dust glows in the current system's stellar class colour and is depth-shaded. Near particles burn bright, distant ones fade. Jump to a red dwarf system and the dust runs red, whilst a pale F-class star washes it near white.

- **Lasers** are coloured according to their type.
  
- **Witchspace** has a look of its own - space an unnatural colour and Thargoids distinctly alien.

- **Space stations** are lived in and coloured to their government, from pristine corporate white to the grubby stations of an anarchy.

- **Planets** are coloured by their economy, agricultural green to industrial steel.

### Dash

- **A modernised dash** with full-resolution LCD indicators and an optimised layout.

- **Warning lamps** on the dashboard for altitude and cabin temperature flash faster the more severe the condition. Additional lamps show when you are in the station's safe zone, when mass locked and when the docking computer is engaged.

- **An active scanner** with an animated ping radiating out across the dish.

- **A depth cue on the scanner** - ships below the *z plane* are drawn behind the dish, for a 2.5D look.

- **Dynamic palette switching** gives the dash a palette of its own, swapped in mid-frame for more colours, in homage to the original's mid-frame reprogramming of the Video ULA.

### Docked (the F-key screens)

- **VT220-styled terminals** for the *new-but-old* look.

- **Teletype printing** - text types to the screen with a block cursor and an electronic chirp.

- **Multicoloured text** on the hardware text layer.

- **Optimised market screen** (<kbd>F1</kbd>) - no more item-by-item prompts: the whole market on one screen, and buy and sell from the same terminal screen.

- **Enhanced equipment screen** (<kbd>F3</kbd>) - cursor keys to select an item, and one-touch buying.

- **Enhanced charts**, galactic (<kbd>F4</kbd>) and local (<kbd>F5</kbd>), with stars coloured according to their stellar classification.

- **Chart a course** through the stars - on the galactic chart (<kbd>F4</kbd>) select a system and let the navigation computer plot a safe(ish) route that avoids anarchies (<kbd>1</kbd>) or the shortest route (<kbd>2</kbd>). After each jump the navigation computer selects the next system for you.

- **Enhanced planetary data screen** (<kbd>F6</kbd>) with animated graphics.

### Gameplay

- **Mission impossible** no longer: eight missions collated from across the 8-bit versions, together for the first time.
  - **Trumbles** are in, and they are cute until they are not!
  - **One mission has *stellar* consequences** - it can pay to go back afterwards.

- **GAL-TEL** - a bulletin board for earning extra credits. Dial in (<kbd>F2</kbd>) and see what is on offer.
  - goat-souped descriptions and offers
  - contracts ranging across a number of "specialities"
  - speciality rankings - the higher you rate, the more "interesting" the offers

- **Scanner zoom** - 2x magnification for close combat situational awareness.

- **Find** the easter egg!

### Equipment

- **Stellar compass** to make locating the local star easier (<kbd>N</kbd>).

- **[ Classified ]** - earned by completing a mission for Her Majesty's Space Navy, and you will *need* it later.

- **[ Classified ]** - experimental military-grade equipment for when Her Majesty's Space Navy has need of you for a special mission.

- **Per-laser reticles** for pulse, beam, mining and military lasers, and the reticle colour can be changed (<kbd>L</kbd>).

### Cut scenes and transitions

- **Hyperspace** - strap in as the engines spool up; the stars stretch and streak past while the ship jolts through the hyperspace tunnel.
  
- **Launch** - clearance straight out of how you remember it, then await the tunnel light sequence and launch.

- **Dash** powers down when docked (no high-energy emissions are allowed in the space dock) and powers up for launch.

- **Docking** is no longer a cut to a static hangar. Watch your Cobra glide in and gently settle in its docking bay.

### Sound

- **Panning lasers** - the laser sound pans with the left and right views.

- **[Nagging Nora](https://www.whatdotheyknow.com/request/cockpit_voice_warning_lines)** - a cockpit voice that warns when altitude is too low or the cabin too hot.

- **Full symphonic**(ish) docking music on all twenty-four of the X16's voices.
  
- **Intro music** - a title theme on the X16's FM and PSG chips to set the mood before you launch.

## System requirements

- **Emulator.** The official Commander X16 emulator, [Release 49 ("Pyrite")](https://github.com/X16Community/x16-emulator/releases/tag/r49) or later, with the ROM that comes in the same download. **Elite 0x10** is tested with the R49 ROM. Unpack the release into a folder and run `x16emu -fsroot /path/to/folder`, and the game starts by itself.

- **Real hardware.** 
  - A Commander X16 with the R49 ROM or later (earlier may work but untested).
  - VERA firmware updated to R49.0.6 (contains VERA FX line updates). The firmware can be downloaded from the [Commander X16 Discord](https://discord.com/channels/547559626024157184/1562510777322049717) (you will need to join the X16 Discord).

## Manuals

The original Elite came boxed with *The Space Traders Flight Training Manual*, *The Dark Wheel* novella and a keyboard strip for the red function keys.

**Elite 0x10** has its own, the [Commander Orientation Manual](docs/manuals/elite-0x10-manual.pdf), a PDF that comes with the release. It puts three guides together, with a key reference in place of the strip, and you can also read them here:

- [Quick start guide](docs/manuals/user-guide.md) - a short guide to **Elite 0x10** and a tour of the game.

- [Key reference](docs/manuals/key-reference.md) - a reference sheet for all the key bindings.

- [Contracts guide](docs/manuals/contracts.md) - a guide to **GAL-TEL** and the contracts BBS.

A short story, [*The Same Ship?*](docs/manuals/the-same-ship.md), is included in homage to the original release. It is also available as a print-quality [PDF](docs/manuals/the-same-ship.pdf).

## Acknowledgements

- Elite was created by [Ian Bell](http://www.elitehomepage.org/) and [David Braben](https://x.com/davidbraben), and is copyright (c) Acornsoft 1984/1986.
  
- [Mark Moxon](https://github.com/markmoxon) for his [fully documented source code for BBC Master Elite](https://github.com/markmoxon/elite-source-code-bbc-master), without which none of this would have been possible. The annotated source code is (c) [Mark Moxon](https://github.com/markmoxon).

## Disclaimer

- Neither [Ian Bell](http://www.elitehomepage.org/), [David Braben](https://x.com/davidbraben), Acornsoft nor Frontier Developments are affiliated with this project in any way.

- This project uses [Mark Moxon](https://github.com/markmoxon)'s annotated source but is not affiliated with or endorsed by [Mark](https://www.bbcelite.com/).

## Licence

- Elite is (c) Acornsoft 1984/1986, by [Ian Bell](http://www.elitehomepage.org/) and [David Braben](https://x.com/davidbraben). No claim is made over their rights, and no licence to them is granted by this project.

- This project uses [Mark Moxon](https://github.com/markmoxon/elite-source-code-bbc-master)'s annotated reconstruction of the game, translated for the X16's toolchain. [Mark's repository](https://github.com/markmoxon/elite-source-code-bbc-master) is intentionally unlicensed, which under GitHub's rules permits reading and forking and no other use, and the same applies to the translation here.

- The original rights holders keep every right, and this project is offered in the same educational and non-profit spirit as [Mark's](https://github.com/markmoxon/elite-source-code-bbc-master).

- This project uses [ZSMKit](https://github.com/mooinglemur/zsmkit) an advanced music and sound effects engine for the Commander X16 by [Mooinglemur](https://github.com/mooinglemur) used under the [MIT licence](https://github.com/mooinglemur/zsmkit/blob/main/LICENSE).

- The manual, the guides and the short story in `docs/manuals` are released under the [Creative Commons Attribution-NonCommercial-ShareAlike 4.0 International Licence](docs/manuals/LICENSE).

- The port's own code and tools, everything else in this repository except the translated game source, are released under the [MIT licence](LICENSE).
