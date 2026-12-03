# godot-testing

- `godot-visual-test`: play a scripted run, save screenshots at checkpoints, and compare them with approved images.
- `godot-performance`: run the same stretch before and after a change, and compare frame, GPU and script time, draw calls, nodes and memory.
- `godot-import-check`: find import settings that cost memory, size or quality: textures too big for phones and browsers, music that doesn't loop, long WAV files, blurred pixel art. Its script needs only Python.

Each skill includes its scripts. `godot-visual-test` and `godot-performance` need Godot. Checked on Godot 4.7.2 and 4.8 beta 2 with a real game (Forward+, GPU rendering).
