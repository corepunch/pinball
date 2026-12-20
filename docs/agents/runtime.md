# Ownership and behavior

- Keep `App/Core` independent of SpriteKit, UIKit, and AppKit. Tests and tools must
  reuse production physics, rules, input, and projection rather than alternate implementations.
- `PBGame` consumes atomic input on the render thread. UIKit callbacks must not read or mutate
  live physics to select controls. Send gameplay presses through `setPrimaryPressed:`.
- Menus/pause receive pointers first. Press anywhere to charge a ball waiting at the plunger;
  otherwise the ball's screen half chooses a flipper. Latch until release. Multiball chooses the
  lowest free, non-captive ball. Cancellation/interruption discards charge without launching.
- `PBGameUI` owns the overlay, menus, effects, and input capture; `PBGameHUD` owns gameplay
  presentation. Decorative nodes pass touches through. Queue live SpriteKit mutations through
  `applyChange:`; the game lock alone does not protect SpriteKit writes.
- `PBTablePresentation` owns shared flat overhead framing, safe-area layout, projection, and
  fitted display bounds. Camera changes must update preview tools and projected checks together.
- Ball sprite and physical sphere share radius **0.03417** from source, about 1/15 of screen width
  in diameter. No visual-only enlargement. Preserve contact-driven rubber strain.
  Verify readability at normal speed, not only in an enlarged slow-motion capture.
- The shooter gate rotates in the table plane around endpoint `a`. Solver and sprite share
  `PBGateGeometry`.
- Sprite guides keep the shared collision outline. Flippers keep a small contrasted hinge detail.
  Slingshot triangles are drawn from their colliders: the `body` wall's points are the rounded
  corners' arc centres, its radius the corner radius (0.016), with a small bolt at each arc centre
  clear of the edge. The kicker capsule lies on the long face and is not drawn separately.
  Aprons likewise sweep corner centres by 0.012, keeping their faces. Base plastics are not drawn;
  they remain table data for layout and spacing checks.
- Do not add mechanisms or change physics during a visual pass unless requested. Preserve the
  approved lower kit, centred left of the phone because the shooter lane occupies the right side.
- The four lower straight channels share **0.08125 clear width** between physical faces, with
  lamps/rollovers centred in each. The lower-kit axis is currently x = 0.457; derive it from the
  flipper pivots in tools. Use the same straight-section target for authored upper re-entry lanes;
  bends and mouths may need additional clearance. Do not measure between wall centrelines.
