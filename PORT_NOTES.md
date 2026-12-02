# Pokémon Insurgence → mkxp-z (macOS arm64) port notes

Every change made to get the game running under mkxp-z is listed here, so a
later crash can be traced back to (or ruled out as) a port change.

* Engine: `mkxp-z.aarch64.app` (mkxp-z 2.4.2, **Ruby 3.1.3**, RGSS1 mode).
* Untouched original: `../Insurgence-backup` (full copy taken before any change).
* Script numbers (`NNN`) are mkxp-z's script indices — the `062` in an error like
  `062:AudioUtilities:918` — and match `scripts_src/NNN_*.rb`.
* Every edit inside a script is marked with a `# PORT:` comment
  (`grep -rn "PORT:" scripts_src`).

---------------------------------------------------------------------------

## 1. Workflow

```sh
# edit scripts_src/NNN_Name.rb, then:
/opt/homebrew/opt/ruby@3.2/bin/ruby port_tools/check_scripts.rb   # compile-check all scripts
/opt/homebrew/opt/ruby@3.2/bin/ruby port_tools/scripts_pack.rb    # -> Data/Scripts.rxdata
port_tools/run.sh 30                                               # launch, log to port_tools/last_run.log
```

`Data/Scripts.rxdata` is now a build artifact of `scripts_src/` — edit the `.rb`
files, never the `.rxdata`.

| Tool | Purpose |
|---|---|
| `port_tools/rgssad_extract.rb` | List/extract an RGSSAD v1 archive (key 0xDEADCAFE). |
| `port_tools/scripts_unpack.rb` | `Data/Scripts.rxdata` → `scripts_src/NNN_Name.rb` + `_index.txt` (order, ids, exact names). CRLF→LF (Ruby's lexer already reads `\r\n` as `\n`, so no behaviour change). Refuses to overwrite an existing `scripts_src/`. |
| `port_tools/scripts_pack.rb` | `scripts_src/` → `Data/Scripts.rxdata`. |
| `port_tools/check_scripts.rb` | Full VM compile of every script. Catches `Invalid break/retry` which `ruby -c` misses. |
| `port_tools/event_scripts.rb` | Extracts the Ruby embedded in map / common / troop events (Script commands joined like `Interpreter#command_355`, script conditions, move-route scripts), compile-checks it, dumps it to `port_tools/event_scripts.txt` for grepping. |
| `port_tools/run.sh [secs]` | Launch mkxp-z for N seconds, capture stdout/stderr, kill it afterwards. |
| `port_tools/devtools.rb` | Debug aids, only active with `INSURGENCE_DEVTOOLS=1` (see §8). |

Ruby for the tools: Homebrew `ruby@3.2` (keg-only, `/opt/homebrew/opt/ruby@3.2/bin/ruby`).
mkxp-z embeds 3.1.3; Homebrew's `ruby@3.1` is disabled, 3.2 is the closest
installable. System Ruby (2.6) is not used.

---------------------------------------------------------------------------

## 2. Game data

* `Game.rgssad` (RGSSAD v1, 885 entries, all under `Data/`) extracted to loose
  files in `Data/`, then renamed to **`Game.rgssad.disabled`** so mkxp-z and the
  scripts' own `safeExists?("./Game.rgssad")` checks use the loose files.
  * Skipped the archive's `Data/.DS_Store` (Finder junk from the dev's Mac).
  * Also extracted but never loaded by the game:
    `Data/Scripts- DOESNT LAG (Scene_Map and a bunch ofo ther shit).rxdata`.
  * **Collision:** `Data/eggEmerald.dat` existed loose (13,634 B, 2019) *and* in
    the archive (13,636 B, one extra egg move). With the archive present,
    `pbRgssOpen` reads through `load_data` and RGSS looks in the archive first,
    so the shipping game used the archive copy → the archive copy now wins.
    The old loose file is in the backup.
* No files under `Graphics/`, `Audio/` or `Fonts/` were touched.
* All audio is WAV (PCM, plus 2 MS-ADPCM and 1 float) — no MIDI, so mkxp-z's
  "No soundfont specified" warning is harmless.

---------------------------------------------------------------------------

## 3. `mkxp.json`

| Setting | Why |
|---|---|
| `preloadScript` += `scripts/preload/insurgence_port.rb` | The compatibility shim, §4. Runs after mkxp-z's own `win32_wrap.rb`. |
| `"fontHeightReporting": 1` | Every font in `Fonts/` has a **positive** `hhea`/`typo` descender (should be negative). Windows GDI used the separate `usWin*` metrics so it looked fine on RGSS; SDL_ttf computes line height = ½ em (~13 px for size 31) and clipped the bottom half of all text. Mode 1 uses the real rendered height. No font files changed. |

---------------------------------------------------------------------------

## 4. Preload shim `scripts/preload/insurgence_port.rb`

Emulates what Windows/RGSS1 provided; keeps OS emulation out of the game scripts.

### RGSS semantics
* **Top-level methods are public** (`Object.method_added` hook). In RGSS,
  `def` at a script's top level makes a *public* method; plain Ruby (mkxp-z) makes
  it private. The scripts depend on RGSS's rule: battle code calls
  `Kernel.pbPushRecent` / `Kernel.pbGetMegaSpeciesList` (top-level defs, ~100
  `Kernel.xxx` call sites), and 147:PokemonSystem only keeps SpriteResizer's
  `pbSetResizeFactor` when `Kernel.respond_to?("pbSetResizeFactor")` is true —
  without this the game ran at 640×480 with the 512×384 picture in a corner.
  Only methods def'd at a script's top level (`<main>`) are affected.
* `Bitmap.new(file)`: mkxp-z raises `SDLError`/`PHYSFSError` (subclasses of
  `Exception`), RGSS raised `StandardError`s; the scripts rely on bare `rescue`
  (e.g. an event with no graphic loads `"Graphics/Characters/"`). Translated to
  `Errno::ENOENT` (dirs/empty names) or `RGSSError`.
* `Bitmap#draw_text` / `#text_size` call `to_s` on non-String text like RGSS
  (mkxp-z raises `TypeError`).
* **Screen capture for transitions** (`Graphics.insurgence_window_snapshot`):
  replaces what `rubyscreen.dll` did for 037's `Graphics.snap_to_bitmap` — a grab
  of what the *window* shows. mkxp-z's native `snap_to_bitmap` renders the
  current scene, which after `Graphics.freeze` may already be covered
  (`pbBattleAnimation` blacks out a viewport, then transitions), so the frame is
  captured at `Graphics.freeze` (= the image mkxp-z freezes) and used until the
  next `Graphics.transition`. Enables the 7 special transitions in 060.
* Mouse buttons: the game replaces `Input.update/press?` with its own Win32
  polling, so win32_wrap's `VK_LBUTTON` answer reached the game's keyboard-only
  `press?`. The shim keeps mkxp-z's native input state updated each frame and
  answers mouse buttons from it (DexNav mouse controls).

### Removed Ruby 1.8 core APIs
* `Thread.critical` / `Thread.critical=` → plain flag (game code is
  single-threaded; used by 036/057's own `Thread.exclusive` and WeakRef).
* `Array#nitems` (non-nil count) — PC boxes (119), party-full checks.

### Ruby 1.8 data
* `Marshal.load` from an **IO** tags valid-UTF-8 strings as UTF-8. Strings in
  1.8 files (`messages.dat`, save files, …) have no encoding and load as binary,
  which then raises `Encoding::CompatibilityError` next to the scripts' UTF-8
  literals ("Pokémon"). mkxp-z's `load_data` already does this. In-memory loads
  (`Marshal.load(Marshal.dump(x))`) are left alone.

### Environment / Win32API (extends win32_wrap's `Win32API_Impl` table)
* `ENV["TEMP"]` ← `TMPDIR`.
* Fake game window = handle 42 (as win32_wrap): `GetForegroundWindow`,
  `GetWindowThreadProcessId`/`GetCurrentThreadId` (same thread), `FindWindowEx`,
  `GetWindowRect`, `SetWindowTextA` (→ window title), `GetSystemMetrics`
  (display size), `SetWindowPos`/`ShowWindow`/… no-ops.
  **Without these the game ignored all keyboard input** (145 drops keys unless
  the foreground window belongs to the game thread) and `pbFindRgssWindow` raised.
* `GetPrivateProfileString` reads the real `Game.ini`.
* Registry calls fail with "not found" (no RTP paths, no font folder).
* `GetUserName` ← `System.user_name` (default name suggestions).
* `SHGetKnownFolderPath` fails → **saves go in the game folder** (see §7).
* Winsock: network reported **down** (`socket()` = -1, `ENETDOWN`); see §7.
* No-ops: `rubyscreen.dll` `TakeScreenshot` (F8 screenshots), `gif.dll`, MCI/waveOut audio,
  `LoadLibrary`, process priority, font install, power status, `RtlMoveMemory`.
* `Win32API.new("./rubyscreen.dll", …)`: path prefixes stripped (win32_wrap
  would raise `NameError: wrong constant name`).

---------------------------------------------------------------------------

## 5. Script changes (Ruby 1.8 → 3.1)

### Syntax / compile errors
| Script | Change | Why |
|---|---|---|
| 062 AudioUtilities | 23× `when N:` → `when N then` | 1.8-only syntax. |
| 157 PokemonUtilities `pbIsJsonString` | regex `/…\x7f-\x9f…/` → `/…/n` on `str.b` | invalid multibyte escape in a UTF-8 regex; `/n` on bytes = 1.8 semantics. Returns only true/false. |
| 105 PokemonNotebook | `break` → `return` in "(Cancel)" | `break` outside a loop. In 1.8 it raised/unwound; intent is "do nothing". |
| 189 Connect/Register/Login | removed 2× `break` after `return tradeorbattle` | unreachable; compile error in 1.9+. |

### `proc` with `return` → `lambda` (104 sites)
In 1.8, `Kernel#proc` made a **lambda**, so `return` left the proc. In 1.9+ it is
a plain Proc and `return` raises `LocalJumpError` for handlers made at top level.
Converted exactly the `proc` blocks that `return` from their own body (found by
parse tree; an independent audit found the same 104). Every one is called with
exactly its declared parameter count, so strict lambda arity is safe:
062 (3 local procs in `pbPlaySoundData`), 086 (1 `onMapSceneChange`),
088 (41: all hidden-move CanUse/Use handlers + Surf/Strength/Waterfall/Dive/
Rock Climb `onAction`), 102 (52: Scuba Gear, PikaPad, Rocket Boots, X items,
Dire Hit, Guard Spec, battle-only items, **any Poké Ball** `addIf`),
104 (3: Poké Radar encounter/battle hooks — every grass step), 128 (2: roaming),
144 (2: Chatter).

### Byte access (`String#[]` returned an Integer in 1.8)
| Script | Change |
|---|---|
| 059 SpriteWindow `GifBitmap` | `file[len-1]!=0x2F`, `filestring[0]==0x47` → `getbyte` |
| 059 `StringInput` | `getc` → `getbyte` (was the root of "comparison of String with 6" — species/move data reads), `each` → `each_line`, buffer kept binary (byte offsets like 1.8), `alias getbyte getc` (Ruby 1.9+ `Marshal.load` reads IO-like objects via `getbyte`; 1.8 used `getc` — battle records) |
| 059 `MiniRegistry.read` | REG_QWORD `data[i]` → `getbyte` (unreachable) |
| 062 AudioUtilities | WaveData/WaveForm sample buffers: `getbyte`/`setbyte`, buffers binary; ogg/mp3 header parsing in `getPlayTime` |
| 085 PokemonTextEntry | `ToUnicode` buffer `buf[j]` → `buf.getbyte(j)` (8×) |
| 058 DrawText | `isWaitChar(realtext[i])` → `isWaitChar(realtext.getbyte(i))` — always false in 1.8; Ruby 3 would start breaking lines at wait chars |
| 171 Main_System (GTS letter sort) | `s[0] += i` → `setbyte` |
| 159 Compiler (8×), 044 PBIntl | UTF-8 BOM check `line[0]==0xEF…` → `getbyte` (Egglocke import uses 159's reader) |
| 037 SpriteResizer `asOpaque` | `data[j]=0xFF` → `setbyte` |
| 032 Sockets URL encoding | `.b` strings + `s.getbyte(0)` (byte-wise `%xx` like 1.8) |

### Other 1.8 → 3 semantics
| Script | Change | Why |
|---|---|---|
| 186 Deuks_Region `getRegion` | `split('').map` → `split('').to_a` | blockless `map` returned an Array in RGSS's Ruby 1.8.1; an Enumerator now (crashed `PokeBattle_Trainer.new`). |
| 084 PokemonMessages `pbEventCommentInput` | `x = *args[n]` → `x = args[n]` | 1.8 `x = *5` gave `5`, Ruby 3 gives `[5]` → particle effects (033) and Footprints "NoFoot" (206) stopped matching. |
| 205 JSONTranslator | `instance_variables[i]` → `.to_s` | Symbols in 1.9+; code mutates the name to strip `@`. |
| 159 Compiler `getConstantName` | `return c` → `c.to_s` | `constants` returns Symbols in 1.9+. |
| 024 Scene_Movie | `array.to_s` → `.join` | 1.8 `Array#to_s` was join. |
| 179 ChallengeChampionship | `"Error: "+$!` → `+$!.message` | 1.8 had `Exception#to_str`. |
| 044 PBIntl `_INTL`/`_ISPRINTF`/`_MAPINTL`/… (4×) | `string.clone` → `string.dup` | `clone` keeps the frozen flag; `nil.to_s`/`true.to_s`/… are frozen in Ruby 3, so `gsub!` raised `FrozenError` (e.g. 203 GTS `_INTL(obj["obtainText"].to_s)`). For 1.8's unfrozen strings `clone` == `dup`. |
| 159 Compiler `pbCompilerEachPreppedLine` | lines read `"rb"` tagged UTF-8 when valid | Egglocke import: binary nicknames would raise `Encoding::CompatibilityError` next to UTF-8 text. |
| 159 Compiler `strSize`/`encodeString` | `length` → `bytesize` | byte-length prefixes (debug compiler). |
| 097 PokemonParty, 171 Main_System | team/egg exports open `'w'` → `'wb'` | mkxp-z sets `default_internal=UTF-8`; text mode would transcode and fail on binary strings. 1.8 wrote bytes as-is. |
| 185 Socket, 032 Sockets | `size`/`[0,n]` → `bytesize`/`byteslice` on send/recv | byte counts (network is down anyway). |
| 205, 210 | `Fixnum` → `Integer` (2×) | deprecated alias in 3.1, removed in 3.2. |
| 10 scripts | `File/Dir/FileTest.exists?` → `exist?` (50×) | deprecated in 3.1, removed in 3.2. |

### Behaviour that differs between RGSS1 and mkxp-z (kept identical to RGSS1)
| Script | Change | Why |
|---|---|---|
| 037 SpriteResizer `Graphics.snap_to_bitmap` | temp-file grab via `rubyscreen.dll` → `Graphics.insurgence_window_snapshot` (preload); post-processing unchanged | The DLL can't load; mkxp-z provides the same image (§4). Restores the screenshot-based battle-intro transitions (breaking glass, mosaic, zoom-in, stripes, scroll, shrinking/rotating pieces, splash). |
| 086 PokemonField (battle intro) | `if false && Sprite.method_defined?(:wave_amp) …` / `radial_blur` | RGSS2-only effects. They never ran under RGSS1, but mkxp-z defines both methods even in RGSS1 mode (before the snapshot fix they also crashed on a `nil` screenshot in 2 of ~15 wild-battle intros). `false &&` also skips the `rand(15)` like RGSS1. |
| 059 GifLibrary | `gif.dll` only on Windows | 32-bit Windows DLL. GIFs load via mkxp-z's Bitmap (first frame). Only 2 GIFs exist (`Pictures/z_4.gif`, `Battlers/egg.gif`). |
| 114 PokemonLoad `FontInstaller.install` | returns early off Windows | mkxp-z loads `Fonts/` itself; otherwise it copied the .ttf files to junk `\Windows\Fonts\…` paths in the game folder and told the player to restart. |

### H-Mode7 (MGC_Hmode7.dll) → new script **213 "HM7 Lite (mkxp-z port)"**
`MGC_Hmode7.dll` drew the `[HM7]` maps — ground *and* characters — pixel by
pixel. Reachable HM7 maps: **689** Torren intro fly-over, **676** Torren Soaring,
**749** Holon Soaring, **690** Throne of the Hegemon (677/678/679 are never
transferred to). Script 213 (the former empty slot 213, so no script numbers
moved) replaces only the DLL's rendering; the H-Mode7 scripts 208–212 are
unchanged and run as on Windows (camera maths, map looping, 8-direction
characters, Q/W camera rotation + T/Y zoom while soaring, the intro's
rotate/tilt/360° spin/zoom cutscene driven by variables 157–159, soaring HUD,
menu/key-item locks, follower hidden).
* **Ground:** `HM7::GroundTexture` — an 80×80-tile window of the map around the
  camera (2560 px, ~26 MB), stored toroidally so scrolling only redraws entering
  rows/columns; wraps on `[X]`/`[Y]` looping maps. Animated autotiles (water)
  are redrawn progressively, 300 tiles per frame.
* **Projection:** the exact inverse of `HM7::Surface#update_screen_coordinates`,
  per screen row. Slant 0 → up to 4 rotated/zoomed sprites; slanted at 0°/180°
  → one 1-texel strip sprite per row; slanted *and* rotated → one rotated sprite
  per row clipped by a 1-pixel `Viewport` (those viewports copy the map
  viewport's screen tone and shake).
* **Characters:** a Sprite per `HM7::Surface` at its projected position, zoomed
  by its row, raised by `altitude/8` px (e.g. the Emolga taxi flies above its
  `soar_marker`), opacity/blend from the event.
* HM7 frame kept at 640×480 / centre x=320 like the original (cropped to the
  512×384 screen, as RGSS1 cropped it).
* Cost: ≈2 ms/frame worst case (forced full redraw, rotated); 40 FPS throughout.
* **Not reproduced:** heightmap terrain relief and its lighting (the ground is
  a flat tilted plane), the DLL's texture filtering; the horizon fade colour
  is approximated with a per-row tone.

### Original-game bugs fixed (reported during play testing)
| Script | Change | Why |
|---|---|---|
| 021 Scene_Map `update` (DexNav key, D) | `$Trainer.pokegear` → `$Trainer && $Trainer.pokegear` | Pressing D before the trainer exists (intro) raised `NoMethodError: undefined method 'pokegear' for nil` — same on Windows/Ruby 1.8. All other overworld hotkeys (Q W E T Y S M V F P O F5 X) were tested during the intro and are fine. |

### Left alone on purpose
* Lone `\r` in 023:57, 032:541, 053:11, 059:5066 — whitespace in both 1.8 and 3.
* 151:1761 — Latin-1 `é` inside a `=begin` comment.
* 201 `thing` (fullscreen hack) and 170 Crash_Stopper — entirely commented out.
* `if x = literal` warnings (065, 074, 164, 059's `$giantdick=nil`) — same
  (buggy) behaviour as on Windows.

---------------------------------------------------------------------------

## 6. Event data (maps / common events / troops)
21,158 embedded Ruby snippets extracted with `port_tools/event_scripts.rb`; all
compile under Ruby 3 except two that are **pre-existing game bugs** (also broken
on Windows, not changed):
* Map601 "Medic's Tent" event 3 'pine': mart list contains `:SNOREBALL:,` (syntax
  error) — the Interpreter shows a script-error box instead of the shop.
* Map704 "Battle Pyramid" event 7: a script fragment after "Exit Event
  Processing" (unreachable).
No `Fixnum`, Win32API, byte-indexing or `proc`-return issues in event code.

---------------------------------------------------------------------------

## 7. Known differences from the Windows version

* **H-Mode7 maps** (intro fly-over, Soaring, Throne of the Hegemon) are drawn by
  script 213: same camera, tilt, rotation, zoom and characters, but the ground is
  a flat plane — no heightmap hills/valleys or terrain lighting (§5).
* **Saves** live in the game folder (`Game.rxdata`, `Game_1.rxdata`, …,
  `Save_0_Backup_*.rxdata`). Windows kept them in
  `%USERPROFILE%\Saved Games\Pokemon Insurgence\` — copy those files here to
  continue a Windows save.
* **Online features** (trade/battle server, GTS, Mystery Gift download, metrics)
  report "Server is not online…" — the scripts drive raw Winsock with pointers.
* **F8 screenshots** do nothing (`rubyscreen.dll` `TakeScreenshot` is a no-op).
  Screenshot-based transitions do work, via mkxp-z's own snapshot (§4).
* **Animated GIFs** show their first frame (2 files).
* Chatter voice recording / generated phone tones (winmm) are silent.
* Region code (`getRegion`, Masuda-style checks) is 0: the script reads the
  Windows registry only when `RUBY_PLATFORM =~ /win32/`.
* Seeded RNG sequences differ from Ruby 1.8 (e.g. the daily lottery number in
  141 uses `srand`).
* Text keyboard entry: `ToUnicode` is unavailable, so the game's own A–Z / 0–9
  fallback is used (no accented characters typed from the keyboard).

---------------------------------------------------------------------------

## 8. Debugging crashes

* mkxp-z prints the Ruby backtrace to stderr; `port_tools/run.sh` captures it in
  `port_tools/last_run.log`. Frames look like `057:BitmapCache:86` → script 057,
  line 86 of `scripts_src/057_BitmapCache.rb`.
* `port_tools/devtools.rb` (only with `INSURGENCE_DEVTOOLS=1`):
  * `INSURGENCE_SNAP_DIR=dir INSURGENCE_SNAP_EVERY=120` — save the screen as PNGs.
  * `INSURGENCE_KEYS="1000:RETURN,1400:RETURN"` — scripted key presses (frame:key).
  * `INSURGENCE_EVAL='2050:ruby code'` — evaluate Ruby at a frame, print the result
    (with backtrace on error), e.g. `pbWildBattle(PBSpecies::RATTATA,3)`.
  * `INSURGENCE_QUIT_AT=frame` — exit cleanly.

### Smoke tests run on the final build
* Boot → non-profit notice → title (512×384) → New Game → HM7 intro fly-over
  (top-down rotated 90° → rotate back → tilt to 50° → 360° spin while tilted →
  zoom) → intro speech scene with message windows; intro variable 157 consumed.
* HM7 maps via teleport: Torren Soaring (fly north, Q-rotate while flying, area
  name HUD, Emolga drawn at altitude over its marker), Holon Soaring, Throne of
  the Hegemon tilting 0° → 80° — 40 FPS.
* Create trainer + Pokémon → `pbSave` → relaunch → Continue → loads into Scene_Map
  with the party intact (UTF-8 names).
* Wild battle (Pikachu vs Rattata): intro, commands, moves, stat changes, enemy AI,
  damage, faint, whiteout, warp.
* Network calls fail cleanly with `Errno::ENETDOWN`; downloads return "".
* BreakingGlass / Mosaic / ZoomIn transitions replayed with `pbBattleAnimation`'s
  freeze → black viewport → transition sequence: they animate the frozen frame.
