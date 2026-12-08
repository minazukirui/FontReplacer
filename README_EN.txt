Font Replacer 1.0.0
===================

Replaces the game font with a custom font from <Game Root>\Fonts\.

- Path only, filename is ignored: put one .ttf / .otf in Fonts (if several, the first by filename order is used).
- Pre-bakes the charset for the system language (or the one set via Language in the cfg) and caches it in Fonts\PreBakeCharsets\; later launches read the cache.

================

Installation
------------

Put FontReplacer.dll into <Game Root>\BepInEx\plugins\FontReplacer\ and launch the game.
FontReplacer.cfg is generated on first launch; see the comments inside the cfg file for the available settings.

Uninstall
---------

Delete the BepInEx\plugins\FontReplacer\ folder and restart the game; the original font is restored.

================

About CM2
---------

CM2 (Custom Missions 2) reads its font from NotoSerifSC-Regular.otf in the game root.
To keep fonts consistent, save another copy of the target font over that file (back up the original first).
When changing fonts, replace both:

  1. The font in Fonts\ (game UI)
  2. NotoSerifSC-Regular.otf (CM2)

================

Performance
-----------

- The plugin is event-driven: it does not scan scenes; it only intercepts when the game reassigns a font to a text.
  For the first ~10 seconds after launch it does a baseline sweep every 60 frames to catch texts that never trigger OnEnable, then stops; map loads do not rescan.
- It bakes the full charset for the current language at startup: 2-8 extra seconds depending on CPU, charset and page count.
- Resident memory is roughly pages × page size (a 2048² page is ~4 MB, a 4096² page ~16 MB).
- A larger PointSize or a smaller atlas increases page count, bake time and memory usage.
- Measured impact on normal gameplay framerate is negligible, including FPS and 1% low.

================

Notes
-----

- Font widths/line heights differ from the original; some buttons or text boxes may show overflow, wrapping or shifted text.
