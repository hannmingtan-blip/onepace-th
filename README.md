# One Pace TH

Unsigned iOS app (SwiftUI + VLCKit 4) that streams One Pace episodes with Thai subtitles.

## Build

`build.sh` needs macOS with Xcode. It unpacks `thai-subs.zip`, generates the
project with XcodeGen and writes `build/OnePaceTH-unsigned.ipa`. GitHub Actions
runs it on every push to `main`.

## Subtitles

`thai-subs.zip` holds one `<arc>-<episode>.ass` per episode: Post-War to Reverie,
and Wano 1-45. All are machine translated except those in `tools/retranslated/`,
which were translated again from the English script.

Always run the translator's output through the cleaner before zipping it:

    python3 tools/clean_subs.py RAW_THAI_DIR "main/Release/Final Subs" OUT_DIR
    (cd OUT_DIR && zip -q -r - .) > thai-subs.zip

The English folder comes from
[one-pace-public-subtitles](https://github.com/one-pace/one-pace-public-subtitles).
The cleaner pairs every Thai line with its English source, keeps only dialogue,
corrects names and applies `tools/by_hand.txt`. Lines it could not use are
printed as JSON.

To retranslate an episode, add `tools/retranslated/<arc>-<episode>.txt` with one
Thai line per entry of `script_lines()`, in order. If an episode has two English
scripts, start the file with `# <name of the one used>`. If the video uses a script
that is not in that repository, start it with `# timed` and write each line as
`start,end,style,Thai`.

## Credits

English subtitles and episodes: [One Pace](https://onepace.net). Catalog and
posters: ladyisatis.
