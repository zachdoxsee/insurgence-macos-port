# Pokémon Insurgence on Apple Silicon (mkxp-z port)

Runs Pokémon Insurgence 1.2 — an RPG Maker XP / Pokémon Essentials fan game
written for RGSS1's Ruby 1.8 — natively on Apple Silicon Macs via
[mkxp-z](https://github.com/mkxp-z/mkxp-z) (Ruby 3.1).

**No game files are included.** You need your own copy of Pokémon Insurgence.
This repository holds only the port: tools, a compatibility preload script, a
patch for the game's scripts, and the mkxp-z config.

## What's here

| Path | |
|---|---|
| `patches/scripts.patch` | Changes to the game's scripts for Ruby 3 / mkxp-z, plus script 213 "HM7 Lite", a Sprite-based replacement for the Windows-only H-Mode7 DLL (intro fly-over, Soaring, Throne of the Hegemon). |
| `scripts/preload/insurgence_port.rb` | Preload shim: Win32API emulation, RGSS semantics mkxp-z lacks, Ruby 1.8 APIs. The other files in `scripts/preload/` come with mkxp-z. |
| `mkxp.json` | mkxp-z config (preloads, `fontHeightReporting` for the game's fonts). |
| `port_tools/` | Archive extractor, script unpack/pack, compile checker, event-script checker, launcher, patch generator, debug hooks. |
| `PORT_NOTES.md` | Every change and why — start here when debugging a crash. |

## Setup

Requires an Apple Silicon Mac, the mkxp-z macOS arm64 build
(`mkxp-z.aarch64.app` with its `stdlib/`), and Homebrew Ruby 3.2 for the tools
(`brew install ruby@3.2`).

From the Insurgence game folder (the one with `Game.rgssad`), with this
repository's files and the mkxp-z app copied in:

```sh
RUBY=/opt/homebrew/opt/ruby@3.2/bin/ruby
$RUBY port_tools/rgssad_extract.rb Game.rgssad .        # extract Data/ to loose files
mv Game.rgssad Game.rgssad.disabled
$RUBY port_tools/scripts_unpack.rb Data/Scripts.rxdata scripts_src
patch -p1 < patches/scripts.patch
$RUBY port_tools/scripts_pack.rb                         # -> Data/Scripts.rxdata
./mkxp-z.aarch64.app/Contents/MacOS/bundle_mkxp-z
```

Saves are written to the game folder (`Game.rxdata`, …); Windows saves from
`%USERPROFILE%\Saved Games\Pokemon Insurgence\` can be copied there.

## Working on the port

Edit `scripts_src/`, then `check_scripts.rb` → `scripts_pack.rb` →
`run.sh`, and refresh the patch with `port_tools/make_patch.rb`. Details in
`PORT_NOTES.md`.

Pokémon is © Nintendo / Game Freak / Creatures. Pokémon Insurgence is a fan
game by its own team. This project is not affiliated with either.
