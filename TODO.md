# TODO

## Settings and configuration

- Add a Settings window (⌘,) so each user can change things without editing JSON.
- Scene launching: let users map scenes to MIDI notes or CCs from their controller, not only to computer keys 1–9 and 0.
  Live stores both in the scene's `KeyMidi` element, so the builder needs a mapping option per scene index.
- Template selection: pick a template from inside the app, keep several (per venue, per band, with or without an audio interface) and choose one per set.
  Show which returns and outputs a template has before using it.
- Edit rules and lineups in the app: list, reorder, add and remove patterns, with a live preview of which stems each one catches.
- Machine settings: default save folder, set name format, gap between songs in bars.

## Matching and preview

- Polish track classification for oddly named stems.
- Better listening: a waveform or level meter, scrubbing, and playing the whole song with its routing.

## Distribution

- Sign and notarize with a Developer ID certificate so teammates can open the app without a Gatekeeper warning.
- Optionally install to `~/Applications`.

## Later

- Optional Rust port of the core, once the Swift version is finished.
