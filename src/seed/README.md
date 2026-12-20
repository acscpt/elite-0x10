# The seed

The files in this folder are the game itself: Mark Moxon's annotated reconstruction of BBC Master Elite, at commit `566fa4f` of [elite-source-code-bbc-master](https://github.com/markmoxon/elite-source-code-bbc-master), translated from BeebAsm to ca65 syntax with the port's hooks patched in. The hooks are the `jmp` shims into the port's own `x16-*.asm` modules, the exported labels those modules call back into, and the BBC blocks the port retired. Every patch is marked `[scaffold-patch]` in the text, with a note on what it does and why.

- `elite-source.asm` is the main game code.

- `elite-data.asm` is the ship blueprints and the text tokens.

- `elite-build-options.asm` is the one hand-kept file: the fixed build choices that the BBC build generates for itself on every run.

- `P.DIALS2P.bin` is the original dashboard image, which the data seed includes as the BBC source did.

The two `.asm` seeds are generated from the original source, converted to ca65 syntax, and assembled as they are. The original source is not needed to build the game. They should not be edited by hand.
