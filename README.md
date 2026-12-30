# Stagehand

Builds Ableton Live performance sets from a library of stem folders.
You pick the songs, and the tool writes a `.als` with every stem routed to the right return track, based on the stem's file name.

Status: working command-line tool (`als-gen`) and a SwiftUI app (`Stagehand.app`), both on the same core.

## The app

```sh
scripts/make-app.sh                  # → build/Stagehand.app (universal, ad-hoc signed)
open "build/Stagehand.app"
```

For development, open `Package.swift` in Xcode and run the `Stagehand` scheme.
The app icon is drawn in `assets/AppIcon.svg`; `make-app.sh` renders it into `AppIcon.icns` on every build, so edit only the SVG.

- First launch asks for the song library; it's remembered in the same `config.json` as the command-line tool.
- Tick songs on the left; the set list on the right is the scene and Arrangement order (drag to reorder).
- Pick a lineup, press **Create Set…**, choose a name and folder. The app creates `<name> Project/<name>.als`.
- Stems no rule places get a sheet with ▶ preview, Show in Finder, a return picker and how to remember the answer.

Distributing to teammates needs a **Developer ID Application** certificate (create it in the Apple Developer account), then:

```sh
SIGN_IDENTITY="Developer ID Application: <name> (<team id>)" BUNDLE_ID="<your reverse-DNS id>" scripts/make-app.sh
ditto -c -k --keepParent "build/Stagehand.app" "build/Stagehand.zip"
xcrun notarytool submit "build/Stagehand.zip" --keychain-profile <profile> --wait
xcrun stapler staple "build/Stagehand.app"
```

## Layout

| Where | What | Who edits it |
|---|---|---|
| `~/Library/Application Support/LiveSetBuilder/config.json` | Path to the song library on this Mac | `als-gen config set-library` |
| `<library>/.live-set-builder/rules.json` | How stem names map to return tracks | The team, by hand or through the tool |
| `<library>/.live-set-builder/Template Project/Template.als` | Returns, outputs and Main track for generated sets | The team, in Live |

The rules and template live inside the library, so they travel with the drive and every Mac uses the same ones.
The template sits in its own project folder because Live only saves sets inside one; a loose `.live-set-builder/template.als` is also accepted.
To edit it, open it in Live, change returns, outputs or widths, and save. Keep at least one song in it: its first song group and audio track are the patterns for new tracks.
`.live-set-builder` is hidden in Finder; press Cmd+Shift+. in an Open dialog to see it.
The `.live-set-builder` and `LiveSetBuilder` folder names come from the tool's first name and stay as they are, so existing libraries and settings keep working.

## Commands

```sh
swift build
.build/debug/als-gen config set-library "/Volumes/KINGSTON/Worship Playbacks"
.build/debug/als-gen init           # writes the default rules.json into the library (never overwrites)
.build/debug/als-gen list           # numbered list of songs (stem sets) in the library
.build/debug/als-gen check          # classifies every stem and lists the unmatched ones; exit code 2 if any
.build/debug/als-gen check --ask    # asks about each unmatched stem and saves the answers to rules.json
.build/debug/als-gen build 78 77 "Goodness of God" --out "~/Music/Sunday Project/Sunday.als"
.build/debug/als-gen build --all    # every song: the fallback project
```

Songs are picked by their number in `list`, their full name, or a unique part of it.
Without `--out`, the set goes to `./Live Set <date> Project/Live Set <date>.als`.
`--library`, `--rules`, `--template`, `--unmatched ask|off|skip`, `--gap <bars>` and `--force` override the defaults; see `als-gen help`.

## What a generated set contains

- Everything from the template that isn't a song: return tracks, Main track, tempo, other tracks.
- Per song: a group (inside the template's top group, `Playbacks` in ours) with one audio track per stem, a scene named after the song (keys 1–9, then 0), an Arrangement block, and a locator at its start. Songs are 8 bars apart.
- Each stem track sends at 0 dB to its return; switched-off tracks have the Track Activator off. Clip settings (warping, follow actions, fades) are copied from the template's clips.
- Before writing, the tool checks the set: unique IDs, valid group links, one slot per scene, one send per return, every audio file present.

How it works: the first audio track that has both a Session clip and an Arrangement clip, and the song group it sits in, are the patterns. They're copied for every new song and stem, with Live's internal IDs renumbered. Return tracks are matched to `rules.json` returns by name (`Guide` matches `A-Guide`).

## Lineups: switching off what the band plays live

When a live player covers a part, switch those stems off for the show:

```sh
als-gen build 3 16 24 --off "drum*,piano*"            # patterns, same matching as rules
als-gen build 3 16 24 --lineup "live drums and keys"  # a named list from rules.json
```

Patterns match stem names, not returns, so `drum*` switches off `Drums` and `Drums (Live)` but leaves `Perc` and loops playing.
Switched-off tracks keep their sends, so switching one back on in Live restores its routing.
Named lineups live in `rules.json`:

```json5
"lineups": {
  "live drums and keys": ["drum*", "piano*", "organ*"]
}
```

## Library scan

Every top-level folder is a song.
Any folder inside it that directly contains audio files is one selectable stem set, so `Song/MultiTracks` and `Song/MultiTracks Short` show up as two choices.
Folders listed under `scan.ignore` (Live's `Samples/Processed`, `Backup`, …) are skipped.

## rules.json

```json5
{
  "version": 1,
  "returns": ["Guide", "Click", "Drums", "Bass", "Guitars", "Keys"],   // must match the template's return tracks
  "rules": [
    { "match": ["bass*", "bajo*"], "send": "Bass" },
    { "match": ["choir*", "bgv*"], "action": "off", "note": "Vocals stay in the set, switched off" }
  ],
  "overrides": { "Some Song/MultiTracks/Weird.wav": { "send": "Keys" } },
  "unmatched": "ask"   // "ask" | "off" | "skip"
}
```

Matching:

- A stem name is split into words: lowercase, accents removed, punctuation treated as spaces, digits split from letters. `01. Wake_Synth Bass2` becomes `01 wake synth bass 2`.
- A pattern matches when its words appear together, in order, anywhere in the name. `synth bass` matches `Wake_Synth Bass_02`.
- A trailing `*` lets the last word match as a prefix: `drum*` matches `Drums`. Without it the word must match exactly: `ag` matches `AG 2` but not `Agua`.
- Overrides win over rules. Among rules, **the first match wins**, so put specific rules before broad ones (`electric piano*` before `electric*`).

Outcomes: `"send": "<return>"` routes the track to that return, `"action": "off"` keeps the track but switches it off, `"action": "skip"` leaves it out.

Comments and trailing commas are accepted, but the tool drops comments when it rewrites the file. Use `note` fields for anything worth keeping.
