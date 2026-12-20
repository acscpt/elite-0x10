# ZSMKit, vendored

ZSMKit by mooinglemur (MIT, see LICENSE): the ZSM music and sound-effect player for the Commander X16. This is the **v2** line, the single-bank build: branch `v2` of https://github.com/mooinglemur/zsmkit at commit `007a526d1b8bbb0e50af1c1c6c04e67e8fcf6eb1` (the tagged releases run to v2.8; main is v3, which spans two banks). Copied 2026-08-30: `src/` (the library and its includes), `zsmkit.cfg`, the upstream `Makefile` (kept for reference; our top-level Makefile builds the library with our own `ca65`/`ld65`), `README.md` (the API reference) and `LICENSE`.

The port loads the built `zsmkit-a000.bin` into one HiRAM bank behind a two-byte `$00 $A0` load header (`out/disk/ZSMKIT.BIN`), keeps its own IRQ handler (never `zsm_setisr`), and calls `zsm_tick` itself. Do not edit these files in place; take a newer upstream commit and note it here.
