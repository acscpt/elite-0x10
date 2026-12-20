# Building

The following tools are required to build **Elite 0x10** from source.

- `cc65`, the 6502 assembler and linker (`ca65`, `ld65`). Debian's package, cc65 2.19-1, builds the game; so does a current build from the [cc65 git repository](https://github.com/cc65/cc65). On Debian or Ubuntu:

  ```bash
  sudo apt install cc65
  ```

- GNU make 4.3 or later: the Makefile uses grouped targets, which older versions of `make` do not understand. On Debian or Ubuntu:

  ```bash
  sudo apt install make
  ```

- Python 3 with Pillow, the imaging library the build uses to make the dashboard, the sprites and the other pictures. The recommended way is a virtual environment, `.venv`, in the top folder of the repository (git ignored). On Debian or Ubuntu, `python3 -m venv` needs the `python3-venv` package:

  ```bash
  # only needed if you do not have a full venv install
  sudo apt install python3-venv

  # create the venv
  python3 -m venv .venv

  # activate the venv
  source .venv/bin/activate

  # install the Pillow package
  pip install Pillow
  ```

  In a new shell, activate it again before building, so that the build's `python3` is the one with Pillow:

  ```bash
  source .venv/bin/activate
  ```

- `mtools` and `unzip`, for the SD card image only.

## Targets

The following `make` targets are defined.

Build the game: `out/elite.prg` and the disk files in `out/disk`.

```bash
make
```

The disk files on an SD card image, `out/elite.img`.

```bash
make image
```

Build, then boot the game in the emulator.

```bash
make run
```

Remove `out/` and `obj/`.

```bash
make clean
```

`make run` requires an X16 emulator and a ROM. These are derived from either environment variables `X16EMU_PATH` and `X16ROM_PATH` that are set manually, or are defined in `.env.local` (which is git ignored by default), or can be passed directly on the command line with `EMU` and `X16_ROM`, e.g.

```bash
make run EMU=/path/to/x16emu X16_ROM=/path/to/rom.bin
```

The release version number is defined in `.env`.

## Debug builds

`make DEBUG=1` includes the debug code in the build, with a generated `build_opts.inc`, e.g.

```bash
make DEBUG=1 REROLL=1 MISJUMP=1
```

- `DEBUG=1` on its own assembles the FPS readout, toggled with <kbd>Ctrl-T</kbd>, and interrupt timing counters for reading in the emulator's debugger.

- `REROLL=1`, with `DEBUG=1`, adds a docked re-roll of the contracts board for fresh contracts (<kbd>Ctrl-F2</kbd>). This mimics leaving the system and returning.

- `MISJUMP=1`, with `DEBUG=1`, makes every hyperspace jump a misjump.

By default these flags are not set and a standard build does not include the debug code.

## Translated source

- The parsed, translated and modified source code is committed in `src/seed/`. The build does not regenerate it.

- Neither [Mark Moxon's annotated source code](https://github.com/markmoxon/elite-source-code-bbc-master), which `bbc/` points at as a git submodule, nor the *translator* is needed to build the game.
