# Agent guide: Pinball

Pinball is an Objective-C iPhone game with custom physics and SpriteKit sprites for both the playfield
and interface. Current user instructions take precedence over these defaults.
When an agreed change replaces a decision, update its documentation and regression checks.

Use the [architecture map](ARCHITECTURE.md) for ownership and the [specialist index](docs/README.md)
when the relevant guide is unclear. Preserve unrelated work.

## Source of truth

- `Scenes/base.xml` defines shared hardware and physics; `Scenes/tables/*.xml` define table
  additions; `Scenes/ramps.xml` defines ramp kits.
- Edit XML, then run `make scenes`. Never hand-edit `GameData/Tables/*.json`.

- [Table data, progression, build configuration and sprite export](docs/agents/tables.md)
- [Runtime ownership, physics and behavior](docs/agents/runtime.md)
- [Visual direction, icons and artwork](docs/agents/art.md)

## Large jobs

- Before downloads/jobs, estimate total additional disk use, including dependencies, caches,
  intermediates, and duplicates. Above **500 MB**, run in the cloud when feasible. Keep large
  working files there, download deliverables only, and preserve irreplaceable masters in persistent
  storage with their location and reproduction steps recorded.
- If local hardware is required or cloud execution is unavailable, explain that constraint before
  creating more than 500 MB locally. Reuse caches; avoid gratuitous installs.

## Verification and handoff

Use [the workflow](CONTRIBUTING.md) for the applicable steps. Reuse unchanged results.

- For code changes: `make test`, then `make iphone`. For scene edits use the generated output above.
  Run Xcode tests and app builds sequentially to avoid shared build-database contention.
- For shipping visuals, use `tools/render_ui_preview.sh`; it captures the real sprite graph in
  software and verifies live positions and input. Label that evidence accurately. `make ui-check`
  checks nodes/input/projection without screenshots. Use normal-speed captures for motion.
- Run analysis tests when changing analysis tools. Documentation-only edits need link, command,
  and consistency checks rather than an app build.
- Report changes, evidence, and limitations. Distinguish builds, installation, and physical-device
  testing. Never claim checks or renders ran when blocked by Metal, signing, services, or devices.
