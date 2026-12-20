# Visual direction

- **Peggle Blast is the framing and HUD reference:**
  [official page](https://www.ea.com/games/peggle/peggle-blast). Use an almost full-width board,
  continuous illustrated scenery, readable HUD, and decoration concentrated at top and bottom.
- Let the rounded display bound the illustration. No inset Roman arch, top HUD panel, bulky 3D
  cabinet, decorative side columns, or white/gold drain/shooter outline. Keep the dark drain well.
- Use a dark navy/petrol playfield with restrained warm pinstripes, following Space Cadet
  for classic pinball contrast: real glowing lamps and the coral ball should stand out. Keep
  the centre quiet and low contrast. The audience still enjoys tactile, inviting pieces; avoid
  busy starfields, painted glowing lamps, neon overload and dot-matrix HUD readouts.
- Decorative surrounds belong in the 2D overlay, outside ball paths. Backgrounds extend behind
  the notch; readable text and finger-sized pause controls respect safe areas.
- Use flat overhead sprites on a compact 1.0 × 1.6 board. Match-3 scale is the reference:
  major targets around 10% of screen width and the ball around 1/15. Keep the whole shooter
  lane and flippers visible. Do not restore a tilted 3D camera as the shipping renderer.
- The compact HUD has one score/target row at top left, pause at top right, and a progress gauge
  along the shooter channel. Do not restore Ball/Save/event rows. Retain the bundled Luckiest Guy
  font's licence/notice files.
- The opaque coral-orange sprite ball reads as uncoated rubber, with a broad soft highlight.
  No chrome or playfield-mirroring treatment.
- Sprite presentation uses baked texture shading and no 3D lighting or reflection passes. There
  is no 3D renderer or model pipeline; do not reintroduce one.
- Display collisions follow rounded screen corners, with no Dynamic Island/notch obstacle.
  Public UIKit APIs do not expose exact corner radii; the current fit estimates from safe areas.

## Artwork

- Generate every icon in a set together as one strip/atlas in one ImageGen call. Author normal,
  selected, pressed, hover, and disabled states together when needed. Use authored states directly;
  never generate icons separately or derive states by script recolouring.
- Edit code-native shapes in source. Verify with actual SpriteKit renders; label generated
  concepts separately. Preserve asset licences and notices.
