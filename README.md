# Stagehand

<img src="assets/AppIcon.svg" width="96" align="right" alt="">

Stagehand builds Ableton Live sets for live shows from a library of multitrack stems.
Pick the songs for tonight, put them in order, and it writes a Live set with one scene per song and every stem routed to the right return track, based on the stem's file name.

It's made for bands that play along to backing tracks: guide, click, drums, bass, guitars, keys.
If someone in the band plays a part live, Stagehand switches that part's stems off for the show.

## Install

You need macOS 13 or later and Ableton Live 12.
Stagehand runs on Apple silicon and Intel Macs.

**With Homebrew:**

```sh
brew install --cask samvitalii/tap/stagehand
```

**Without Homebrew:**

```sh
curl -fsSL https://raw.githubusercontent.com/SamVitalii/stagehand/main/scripts/install.sh | bash
```

This puts Stagehand in `/Applications`, or in `~/Applications` if you can't write to `/Applications`.
It needs no developer tools.

Pick one of the two and stick with it, so updates go to the same copy.

### Update

```sh
brew upgrade stagehand        # Homebrew
```

Without Homebrew, run the `curl` line again.
Either way, your library, rules and settings stay as they are.

### Uninstall

```sh
brew uninstall stagehand      # Homebrew
```

Without Homebrew, move `Stagehand.app` to the Trash.
The app's own setting (where your library is) lives in `~/Library/Application Support/LiveSetBuilder`.

### Why there's no security warning

Stagehand isn't notarized by Apple, because that requires a paid developer account.
Both install methods remove the quarantine flag that would otherwise make macOS refuse to open the app.
If you download the zip from the [Releases page](https://github.com/SamVitalii/stagehand/releases) in a browser instead, macOS will block it: right-click the app, choose **Open**, and confirm once.

## Getting started

On first launch Stagehand asks three things, once:

1. **Your song library:** the folder with one folder per song and the stems inside. Picking the whole drive works too; Stagehand finds the library on it. If the drive isn't plugged in later, the app waits for it.
2. **Routing rules:** **Use Default Rules** saves a starting set of rules into the library (see [Rules](#rules)).
3. **A template:** the Live set that new sets copy their return tracks and outputs from. **Use Starter Template** gives you six returns (Guide, Click, Drums, Bass, Guitars, Keys). Open it in Live (**Open Template in Live** in the File menu), set each return's output to your interface, and save. Guide and Click go nowhere until you do, so a click can't reach the audience by mistake. If you already have a configured set, choose **Use an Existing Set…** instead.

The rules and template are saved next to your songs, so every Mac that uses the same drive gets the same ones.

## Making a set

1. Click songs in the library on the left to add them to the set. Drag to reorder.
2. Pick a lineup at the top:
   - **Full Playback**: every stem plays (vocals stay off, as the rules say).
   - A named lineup such as **Live Drums and Keys**: those stems are switched off because someone plays them.
   - **Custom**: type the stems to switch off, such as `drum*, piano*`.
3. Press **Create Set…** (⌘↩), choose a name and folder.

Stagehand writes `<name> Project/<name>.als`.
Open it in Live: songs are scenes in order (keys 1–9, then 0), and also blocks in the Arrangement with a locator at each start.

If a stem's name matches no rule, Stagehand asks before writing.
Play it, pick where it goes (or switch it off, or leave it out), and choose how to remember the answer: **Every song** saves a rule, **This file only** remembers that one file, **Just this time** doesn't save anything.

## How it works

### The library

Every folder at the top of the library is a song.
Any folder inside it that directly holds audio files is a stem set, so `Song/MultiTracks` and `Song/MultiTracks Short` show up as two choices.
Song folder names like `Goodness of God - Bethel - 63 - Ab` or `Reckless Love - Gb - 83bpm` are read for the title, artist, key and tempo shown in the app.

```
Playbacks/
├── .live-set-builder/          team files, hidden in Finder
│   ├── rules.json
│   └── Template Project/Template.als
├── Song One - Artist - A - 72bpm/
│   ├── Click.wav
│   ├── Guide.wav
│   ├── Bass.wav
│   └── …
└── Song Two/
    └── MultiTracks/
        └── …
```

`.live-set-builder` is hidden in Finder; press ⌘⇧. in Finder or an Open dialog to see it.
Its name comes from the project's first name and stays, so existing libraries keep working.

### The template

Generated sets copy everything that isn't a song from the template: return tracks, the Main track, tempo and any other tracks.
To change returns, outputs or widths, open the template in Live, edit it, and save.
Keep at least one song in it: its first song group and audio track are the patterns for new tracks, including clip settings like warping and fades.
Live only saves sets inside a project folder, which is why the template has one.

### Rules

`rules.json` decides where each stem goes.
Edit it in any text editor; the app also adds rules when you answer **Every song**.

```json5
{
  "version": 1,
  "returns": ["Guide", "Click", "Drums", "Bass", "Guitars", "Keys"],   // the template's return tracks
  "rules": [
    { "match": ["bass*", "bajo*"], "send": "Bass" },
    { "match": ["choir*", "bgv*"], "action": "off", "note": "Vocals stay in the set, switched off" }
  ],
  "overrides": { "Some Song/MultiTracks/Weird.wav": { "send": "Keys" } },
  "lineups": { "live drums and keys": ["drum*", "piano*", "organ*"] },
  "unmatched": "ask"   // "ask" | "off" | "skip"
}
```

What a rule can do:

- `"send": "Bass"` routes the stem to that return track. Returns are matched by name, so `Bass` finds `D-Bass`.
- `"action": "off"` keeps the track in the set, switched off. The default rules do this for vocals.
- `"action": "skip"` leaves the stem out.

How names are matched:

- A stem name is split into words: lowercase, accents removed, punctuation as spaces, digits split from letters. `01. Wake_Synth Bass2` becomes `01 wake synth bass 2`.
- A pattern matches when its words appear together, in order, anywhere in the name. `synth bass` matches `Wake_Synth Bass_02`.
- A trailing `*` lets the last word match as a prefix: `drum*` matches `Drums`. Without it the word must match exactly: `ag` matches `AG 2` but not `Agua`.
- Overrides win over rules. Among rules, **the first match wins**, so put specific rules before broad ones (`electric piano*` before `electric*`).

Comments and trailing commas are allowed, but Stagehand drops comments when it rewrites the file.
Use `note` fields for anything worth keeping.

### Lineups

A lineup is a named list of stem patterns to switch off, for when a band member covers that part live.
Patterns match stem names, not return tracks, so `drum*` switches off `Drums` and `Drums (Live)` but leaves `Perc` and loops playing.
Switched-off tracks keep their sends, so turning one back on in Live restores its routing.

### What's in a generated set

- Per song: a group with one audio track per stem, a scene named after the song, an Arrangement block and a locator. Songs are 8 bars apart.
- Each stem track sends at 0 dB to its return. Track colours match the return, and switched-off tracks are grey with the Track Activator off.
- Before writing, Stagehand checks the set: unique IDs, valid group links, one clip slot per scene, one send per return, every audio file present.

## For developers

Stagehand is Swift 6 with SwiftUI and no third-party packages.
The core (`LiveSetCore`) reads and writes `.als` files, which are gzipped XML.
New tracks are copies of the template's pattern track and song group, with Live's internal IDs renumbered.

| Path | What |
|---|---|
| `Sources/LiveSetCore` | Library scan, rules, planning, set building and validation |
| `Sources/Stagehand` | The SwiftUI app |
| `Sources/als-gen` | The command-line tool, on the same core |
| `Tests/LiveSetCoreTests` | Swift Testing suites |
| `assets/AppIcon.svg` | The icon; `make-app.sh` renders it on every build, so edit only the SVG |
| `packaging/stagehand.rb` | Homebrew cask template, filled in by `release.sh` |
| `scripts/` | Build, release and install scripts |
| `TODO.md` | What's planned |

### Build and test

```sh
swift test
scripts/make-app.sh                  # → build/Stagehand.app (universal, ad-hoc signed)
open build/Stagehand.app
```

Or open `Package.swift` in Xcode and run the `Stagehand` scheme.
One test suite rebuilds songs from a real library; it runs when `STAGEHAND_TEST_LIBRARY` points at one:

```sh
STAGEHAND_TEST_LIBRARY="/Volumes/Drive/Playbacks" swift test
```

### Command line

```sh
swift build
.build/debug/als-gen config set-library "/Volumes/Drive/Playbacks"
.build/debug/als-gen init           # writes the default rules.json into the library (never overwrites)
.build/debug/als-gen list           # numbered list of songs (stem sets)
.build/debug/als-gen check          # classifies every stem and lists unmatched ones; exit code 2 if any
.build/debug/als-gen check --ask    # asks about each unmatched stem and saves the answers
.build/debug/als-gen build 12 7 "Song Name" --out "~/Music/Sunday Project/Sunday.als"
.build/debug/als-gen build 3 16 --lineup "live drums and keys"
.build/debug/als-gen build 3 16 --off "drum*,piano*"
.build/debug/als-gen build --all    # every song in one set
```

Songs are picked by their number in `list`, their full name, or a unique part of it.
Without `--out`, the set goes to `./Live Set <date> Project/Live Set <date>.als`.
`--library`, `--rules`, `--template`, `--unmatched ask|off|skip`, `--gap <bars>` and `--force` override the defaults; see `als-gen help`.

### Releasing

Releases are GitHub Releases plus a cask in [SamVitalii/homebrew-tap](https://github.com/SamVitalii/homebrew-tap).
With the [GitHub CLI](https://cli.github.com) logged in and the tap cloned next to this repo:

```sh
GITHUB_REPO=SamVitalii/stagehand scripts/release.sh 0.2.0
```

It builds and zips the app, writes the cask, then asks before uploading the release and pushing the tap.
After that, `brew upgrade` and the install script both pick up the new version.
