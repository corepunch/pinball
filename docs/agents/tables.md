# Table data and sprite generation

- Author `GameData/Levels.json`, skin JSON, atlas layout, UI control metadata, and Game Center
  mappings directly. `Tests/Fixtures/features.json` is a test fixture, not a shipped level.
- Xcode source folders are synchronized: new source files normally need no project edit.
  Change `tools/make_xcodeproj.py` and regenerate when target configuration changes.
- The shipped campaign has First Light (`aurora`), Crosswind (`meridian`) and Undertow (`tide`),
  each with its own compact single-plane layout and the shared lower kit. The campaign introduces
  elements step by step ([elements and progression](../elements.md)): pops, lanes and stand-ups;
  then drop banks and a spinner; then a catch-and-release scoop and an outlane kickback. A level
  never uses an element before it is introduced, and its goal is its new element. No locks/multiball yet.
  Ramps remain deferred. See [the campaign workflow](../campaign.md) and
  [First Light's detailed shot plan](../aurora.md). Do not restore historical mechanisms from fixtures.
- `make sprites TABLE=<id>` exports the actual code shapes as a rectangular PNG atlas packed by each
  image's outline (quarter turns allowed) with a cut-out mesh per sprite, plus a pivot manifest.
  Keep the long shooter divider intact; trim transparent margins and share identical images. Consumers
  draw meshes, never crop rects. CI regenerates atlases on pull requests. See
  [the sprite export guide](../../Art/SPRITES.md).
