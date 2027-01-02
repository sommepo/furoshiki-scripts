# Bullet Butlers on PSP

For the Japanese release ULJM05941, build `62584CFE`, keep both character tables
beside the Lua file. The main table maps the game's font order. The smaller
table maps the ruby indices used by the scenario. Squares stand for unused
slots. Reading dialogue and looking up words require no changes to the game.

## If some characters appear blank

On some PPSSPP setups, the game draws the first 64 cached characters correctly
and leaves gaps in later lines. If you see gaps, open the reader menu and
choose **In this game → Toggle missing character fix for PPSSPP**. Close
Furoshiki normally, reopen the game and resume. Restarting lets PPSSPP
recompile the drawing routine.

The toggle changes one instruction in the running game's font routine after
checking the build and the original instruction. It leaves the ISO intact.
Emulator states include the change, so loading an older state can undo it.
To turn it off, select the same action again and restart. A fresh boot from
the ISO also starts with the original routine.
