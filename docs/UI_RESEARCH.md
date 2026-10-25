# UI research — every element of the mockup vs. what the protocol supports

## Source of the layout

Figma file `yvuUZwWtBiriRfk1bJ1O3n` ("Remote TV (Community)"), read through the
Figma MCP so the numbers below are the design's own, not eyeballed:

| screen | node |
|---|---|
| Remote tab | `4003:482` |
| "More" sheet | `4003:483` |
| "123" numpad sheet | `4003:481` |

Frame is 360×800. Card is 327×567 at (17, 78), white, radius 13, shadow
`0 0 4 rgba(0,0,0,0.25)`. Tab strip 327×50 at the card top, `#F6F6F6`,
radius 13/13/0/0.

Typography is **Poppins**: tab labels 16 (selected SemiBold 600 `#404040`,
unselected Regular 400 `#828282`), title "Not Connected" Medium 500 16,
sheet labels 10 Regular, sheet title 16 Medium.
`google_fonts` is added for this one reason — the mockup names the family and
Material's default is Roboto.

### "More" sheet (4003:483)

Panel 272×306, `#F6F6F6`, radius 10. Title "More" at (118, 13.5).
3×4 grid of pills 63.8×31.5 (radius 25, white), starting at (25.3, 58.3),
column step 81.3, row step 46.4. Labels, row by row:

```
Index   TV/AV    CH-List
Source  Search   Sleep
Pip     AD/Sub   Info
Tool    Return   Input
```

Cancel button 164×40, `#FFE1E1`, radius 100, label `#FA4343`.

### "123" numpad sheet (4003:481)

Panel 248×279, `#F6F6F6`, radius 10. 3×4 grid of white circles ⌀43.7,
column origins 31/105/180, row origins 35/97/161/227.

```
1  2  3
4  5  6
7  8  9
⌫  0  ✕
```

Bottom-left is a blue (`#2163F0`) backspace glyph, bottom-right a red
(`#E83939`) close cross. No "Done" — tapping ✕ dismisses.

## Feasibility of the sheet items

Checked by name against `enum RemoteKeyCode` in `remotemessage.proto`:

| label | keycode | value | shown? |
|---|---|---|---|
| Index | — | **ABSENT** | no |
| TV/AV | — | **ABSENT** | no |
| CH-List | `KEYCODE_CHANNEL_LIST` | **ABSENT** | no |
| Source | — (`KEYCODE_SOURCE` absent) | **ABSENT** | no — replaced by **Input** (`KEYCODE_TV_INPUT` 178) |
| Search | `KEYCODE_SEARCH` | 84 | yes |
| Sleep | `KEYCODE_SLEEP` | 223 | no — changes TV power state unexpectedly |
| Pip | `KEYCODE_PICTURE_IN_PICTURE` | **ABSENT** | no |
| AD/Sub | `KEYCODE_TV_AUDIO_DESCRIPTION` | 252 | yes (audio description) |
| Info | `KEYCODE_INFO` | 165 | yes |
| Tool | — | **ABSENT** | no |
| Return | `KEYCODE_BACK` | 4 | yes |
| Input | `KEYCODE_TV_INPUT` | 178 | yes |

So the sheet ships **6 of 12**: Search, AD/Sub, Info, Return, Input, plus Menu
(`KEYCODE_MENU` 82) and Settings (`KEYCODE_SETTINGS` 176) and Guide
(`KEYCODE_GUIDE` 172) which the mockup does not show but do exist and are
useful. The six absent ones are omitted rather than shown as dead buttons.

## Row-2 slot left by the removed mic

The mockup's row 2 is Mute · mic · "…". The mic is dropped (see below), so the
middle slot becomes **Search** (`KEYCODE_SEARCH` 84) — the closest thing the
protocol has to "ask the TV for something", and it is the key the reference
itself presses to start a voice session.


Reference: `androidtvremote2` commit `e664a8e1f14ee458b14c646bfb3ea46f10367051` (tag v0.3.2).
Sources read: `src/remote.py`, `src/remotemessage.proto` (enum `RemoteKeyCode`,
`RemoteDirection`, `RemoteMessage`).

Mockup geometry was **measured from the PNG pixels** (blob analysis, not eyeballed):
`docs/ui/remote.png` is 360×800. Every keycode below was read out of
`remotemessage.proto` by name, not from memory.

## Mockup measurements (360×800)

| element | x | y | size |
|---|---|---|---|
| card | 15–345 | 76–646 | 331 × 571, radius ~24, `#F0F0F0` |
| app bar: back arrow | 16–31 | 27–42 | 16 × 16 icon |
| app bar: title text | 49–167 | 27–42 | ~10 px cap height |
| app bar: two right icons | 270–293, 323–341 | 22–41 | 24 × 20, 19 × 19 |
| tab strip (pill) | 17–343 | 78–126 | h 49, `#F6F6F6`, radius ~24 |
| tab labels | 34–95 | 99–109 | two words; second cluster 152–158 |
| row 1: Power (red) | 36–93 | 167–224 | 58 × 58, `#E12D15` |
| row 1: Home | 263–320 | 167–224 | 58 × 58, `#F0F0F0` |
| row 2: three buttons | 36–93, 149–206, 263–320 | 256–313 | 58 × 58 each |
| row 3: Vol rocker | 36–93 | 352–507 | 58 × 156 |
| row 3: Ch rocker | 263–320 | 352–507 | 58 × 156 |
| D-pad up | 128–226 | 357–407 | 99 × 51 |
| D-pad left | 105–155 | 381–479 | 51 × 99 |
| D-pad OK | 155–201 | 406–452 | 47 × 47, `#E8E8E8` |
| D-pad right | 201–250 | 380–478 | 50 × 99, `#D2D2D2` |
| D-pad down | 129–227 | 452–502 | 99 × 51 |
| row 4: three buttons | 36–93, 150–206, 267–324 | 551–607 | 57–58 × 57 |

Colours: `#FFFFFF` page, `#F0F0F0` card and buttons, `#F6F6F6` tab strip,
`#E8E8E8` D-pad segments, `#D2D2D2` one D-pad segment (pressed/highlight state),
`#E12D15` power, `#242424` primary ink, `#23272D` secondary ink.
Card padding 21 px, button gap ~55 px between centres (58 px button + 18 px gap).

## Element-by-element feasibility

### Key codes — verified in `remotemessage.proto`

| element | supported | keycode / message | decision |
|---|---|---|---|
| Power | yes | `KEYCODE_POWER` = 26 | keep, red, row 1 left |
| Home | yes | `KEYCODE_HOME` = 3 | keep, row 1 right |
| Back | yes | `KEYCODE_BACK` = 4 | keep, row 4 |
| Mute | yes | `KEYCODE_VOLUME_MUTE` = 164 | keep, row 2 |
| Vol + / − | yes | `KEYCODE_VOLUME_UP` = 24, `KEYCODE_VOLUME_DOWN` = 25 | keep, rocker |
| Ch + / − | yes | `KEYCODE_CHANNEL_UP` = 166, `KEYCODE_CHANNEL_DOWN` = 167 | keep, rocker (hidden if the TV rejects channel keys — see T7 note) |
| D-pad | yes | `KEYCODE_DPAD_UP` 19, `DOWN` 20, `LEFT` 21, `RIGHT` 22 | keep |
| OK | yes | `KEYCODE_DPAD_CENTER` = 23 | keep, D-pad centre |
| Digits 0–9 | yes | `KEYCODE_0` = 7 … `KEYCODE_9` = 16 (contiguous) | keep, numpad sheet |
| Delete | yes | `KEYCODE_DEL` = 67 | keep, numpad sheet |
| Media prev / rewind / play-pause / forward / next | yes | `KEYCODE_MEDIA_PREVIOUS` 88, `REWIND` 89, `PLAY_PAUSE` 85, `FAST_FORWARD` 90, `NEXT` 87 | keep for tab B2 |
| Info | yes | `KEYCODE_INFO` = 165 | keep in "More" |
| Search | yes | `KEYCODE_SEARCH` = 84 | keep in "More" |
| Menu | yes | `KEYCODE_MENU` = 82 | keep in "More" |
| Settings | yes | `KEYCODE_SETTINGS` = 176 | keep in "More" |
| Input / Source | yes | `KEYCODE_TV_INPUT` = 178 (`KEYCODE_SOURCE` does **not** exist) | keep in "More", labelled "Input" |
| Guide | yes | `KEYCODE_GUIDE` = 172 | keep in "More" |

### Elements that cannot be built as drawn

| element | supported | reason | decision |
|---|---|---|---|
| **Mic / voice** | **no** | Voice needs `start_voice()`: send `KEYCODE_SEARCH`, wait for `remote_voice_begin` with a session id, echo it back, then stream 20 KB `remote_voice_payload` chunks from a microphone. That is a whole feature, not a button, and there is no "tap to speak" keycode. `KEYCODE_VOICE_ASSIST` = 231 exists but opens the TV's own assistant, not our mic. | **removed from the UI**, as instructed. Slot in row 2 filled by Search (`KEYCODE_SEARCH`) |
| Sleep | technically `KEYCODE_SLEEP` = 223 | Not in the mockup; changes TV power state unexpectedly | not shown |
| PIP | **no** | `KEYCODE_PICTURE_IN_PICTURE` absent from the enum | not shown |
| TV/AV, AD/Sub, Index, Tool | **no** | No corresponding enum members | not shown |
| Cast icon | n/a | Not a protocol feature. Repurposed as "switch TV" → discovery | keep icon, change meaning |

### Text input (needed for B3)

`remote.py::send_text` builds a single message — **not** per-character keycodes:

```
RemoteMessage.remote_ime_batch_edit = RemoteImeBatchEdit{
  ime_counter:   <from the TV's last remote_ime_batch_edit>
  field_counter: <ditto>
  edit_info: [ RemoteEditInfo{ insert: 1,
                 text_field_status: RemoteImeObject{
                   start: len(text)-1, end: len(text)-1, value: text } } ]
}
```

So the whole string goes in one frame, and both counters come from the TV. Our
session must therefore track `remote_ime_batch_edit` when it arrives. If the TV
never sends one, the counters are 0 and the reference still sends — behaviour on
the Mi TV must be tested, not assumed.

### App launch (needed for B4)

`remote.py::send_launch_app_command` sends `RemoteMessage.remote_app_link_launch_request{app_link}`
— one field, no keycode. Deep links are plain strings (`netflix://`,
`https://www.youtube.com`). Each must be verified on the Mi TV; anything that
fails gets dropped from the list.

### Long press (needed for repeat)

`RemoteDirection`: `UNKNOWN_DIRECTION` 0, `START_LONG` 1, `END_LONG` 2, `SHORT` 3.
The protocol **does** model long press: send `START_LONG`, then `END_LONG` when
the finger lifts. The reference's `send_key_command` only ever uses `SHORT`
(one tap), and nothing in `remote.py` sends `START_LONG`/`END_LONG` — the TV side
is unverified.

Decision: **do not use START_LONG/END_LONG.** A stuck `START_LONG` (app killed
mid-press, socket drop) could leave the TV in a repeating state with no way to
send the matching `END_LONG`. Instead repeat with a timer that re-sends `SHORT`
every ~180 ms after a 500 ms hold — the same bytes the reference already sends,
so nothing unverified reaches the TV. This is a deliberate deviation and is
recorded here rather than silently guessed.

## Decisions taken

1. Only `SHORT` key injects are ever sent; repeat is client-side.
2. Mic removed; row 2 becomes Mute · Search · "…".
3. "More" sheet contains only: Info, Search, Menu, Settings, Input, Guide, Return(=Back).
4. Touchpad tab (B2) translates swipes into D-pad `SHORT` presses with a distance
   threshold; left/right buttons = OK and Back.
5. Numpad sheet sends digit keycodes + `KEYCODE_DEL`.
6. Keyboard (B3) uses `remote_ime_batch_edit` exactly as above.
7. Apps (B4) use `remote_app_link_launch_request`, verified one by one.
8. Material 3 + built-in Material icons only. No branded assets, no new fonts —
   the mockup's typography is a plain geometric sans, which Material's default
   (Roboto) already approximates; adding `google_fonts` would pull a network
   dependency for a cosmetic gain.
