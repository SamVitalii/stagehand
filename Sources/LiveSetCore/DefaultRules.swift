/// Starting `rules.json`, written by `als-gen init`. Based on the routing of the reference set
/// and the stem names found in the library, including Spanish and Portuguese ones.
/// A rule matches when its words appear anywhere in the stem name; the first matching rule wins,
/// so "Synth Bass" goes to Bass (its rule comes before the Keys rule's `synth*`).
public enum DefaultRules {
    public static let json = #"""
{
  "version": 1,
  "returns": ["Guide", "Click", "Drums", "Bass", "Guitars", "Keys"],
  "rules": [
    { "match": ["guide*", "guia*", "cue", "cues"], "send": "Guide", "note": "Cues are spoken section calls, so they go with the guide" },
    { "match": ["click*", "metronome*"], "send": "Click" },
    { "match": ["drum*", "perc*", "loop*", "kick*", "snare*", "bateria*", "tamb*", "shaker*", "cymbal*"], "send": "Drums" },
    { "match": ["bass*", "bajo*", "baixo*", "sntbass*"], "send": "Bass" },
    { "match": ["electric piano*", "e piano*"], "send": "Keys", "note": "Before the Guitars rule, which would catch \"electric\" and \"e\"" },
    { "match": ["ag", "ga", "eg", "ge", "e", "acoustic*", "electric*", "guitar*", "gtr*", "lap steel*", "mandolin*", "violao*", "ebow*", "dulcimer*"], "send": "Guitars" },
    { "match": ["key*", "teclado*", "piano*", "pno*", "ep", "organ*", "orgao*", "rhodes*", "wurli*", "synth*", "pad*", "string*", "cuerda*", "bell*", "glock*", "mellotron*", "arp*", "brass*", "horn*", "flute*", "sax*", "orchestra*"], "send": "Keys" },
    { "match": ["choir*", "coro*", "bgv*", "bv*", "vocal*", "background*", "vox*", "voz*", "voces*", "alto*", "tenor*", "soprano*", "sop", "baritone*", "oohs*", "harmon*"], "action": "off", "note": "Vocals stay in the set, switched off" },
    { "match": ["fx*", "noise*", "reverb*", "riser*", "sweep*", "atmos*", "ambien*", "drone*"], "send": "Keys", "note": "Background effects. After the vocals rule, so BGVS FX and Vox FX stay off" }
  ],
  "overrides": {},
  "unmatched": "ask",
  "lineups": {
    "live drums": ["drum*"],
    "live drums and keys": ["drum*", "piano*", "organ*"]
  },
  "scan": {
    "ignore": ["Backup", "Ableton Project Info", "Samples/Processed", "Samples/Recorded", "Freeze"],
    "audioExtensions": ["wav", "mp3", "aif", "aiff", "m4a", "flac"]
  }
}
"""#
}
