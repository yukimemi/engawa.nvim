# <img src="https://raw.githubusercontent.com/yukimemi/engawa/main/assets/icon.svg" alt="" width="32" height="32"> engawa.nvim

Join a veranda without leaving Neovim. Run `:Engawa` to open its room list in a split, move to a room with `j` / `k`, and press `Enter` to join. Browser users on the same veranda can join the same rooms.

![Animated demo of engawa.nvim in Neovim: opening :Engawa in a right split, selecting #engawa-dev from the room list, viewing stacked messages with own-message rail and participant highlights, composing a multiline message, and sending it live](assets/demo.gif)

## Installation

You need Neovim 0.10 or newer, `curl`, and the `engawa` executable from [engawa-chat](https://crates.io/crates/engawa-chat):

```sh
cargo install --locked engawa-chat
```

With [rvpm](https://github.com/yukimemi/rvpm) (recommended), load the plugin on the first `:Engawa`:

```sh
rvpm add yukimemi/engawa.nvim --on-cmd Engawa
```

Or add the equivalent entry to `config.toml`:

```toml
[[plugins]]
url = "https://github.com/yukimemi/engawa.nvim"
on_cmd = ["Engawa"]
```

Alternatively, with [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{ 'yukimemi/engawa.nvim', cmd = 'Engawa' }
```

No `setup()` call is required. By default the plugin looks for `engawa` and `curl` on `PATH`. To select a particular build, set `vim.g.engawa_command` to the path of the executable (not a shell command).

### Open a destination directly

```lua
vim.g.engawa_position = "right"  -- "left", "right", or "bottom" (default)
vim.g.engawa_verandas = { friends = vim.fn.expand("~/friends-veranda.toml") }
vim.g.engawa_language = "ja"     -- optional: "en" or "ja"; overrides the node's language
```

`:Engawa` opens or focuses the dashboard. `:Engawa public #engawa-dev` selects the public veranda; `:Engawa friends #Tea room` selects your private config. `:Engawa #Tea room` stays in the current veranda, or uses your default config if no session is open. An exact official name or local alias must identify one room across **both** the ordinary and hidden lists. If names collide, use the full room ID shown in personal settings. Direct navigation doesn't create rooms, bypass a block, or change another client's selection.

To override `vim.g.engawa_position` for one opening, prefix `Engawa` with native split modifiers. These open at the right, left, bottom, and top edges respectively:

```vim
:botright vertical Engawa public #Tea room
:topleft vertical Engawa
:botright Engawa
:topleft Engawa
```

Modifiers work as on `:split`: `:topleft Engawa` opens at the top even with a left default. `:belowright horizontal Engawa` opens below the current window; `:vertical Engawa` follows `'splitright'`. These commands leave `vim.g.engawa_position`, `'splitright'`, and `'splitbelow'` unchanged. An existing dashboard is focused, not moved. Unrelated modifiers such as `:tab` are not forwarded to the split.

The current [rvpm `on_cmd` loader](https://github.com/yukimemi/rvpm/blob/main/src/loader.rs) and [lazy.nvim `cmd` handler](https://github.com/folke/lazy.nvim/blob/main/lua/lazy/core/handler/cmd.lua) replay the first command with its modifiers. If your loader drops modifiers, the first invocation uses the configured position; preload the plugin if that opening needs an override.

Without `vim.g.engawa_language`, the dashboard uses English until the local node reports its configured language. Older nodes default to English. Set the override before opening a session to use it from startup, including for errors.

Inside a room you own, press `R` to rename it (`Enter` confirms), or `D` and choose **Close room** to close it. Other participants cannot rename or close the room.

Press `P` on any room in a list, or inside the room, for **Personal room settings** (`:help engawa-room-preferences`). The prompt shows the official name and stable ID. These settings are local to your node profile and veranda; they survive restarting Neovim and do not require ownership.

- **Set local display name:** choose the name shown on your dashboard. Leave the input blank to clear it. The owner's official name remains visible in details; your alias never changes the room, its invitations, or anyone else's display.
- **Mute room:** hide it from the ordinary room list and activity indicators. You can stay in the room, or open it later from **Hidden rooms** (`H` in the veranda).
- **Block room:** confirm to hide it and leave immediately if joined. You cannot join or sync that room until you restore it. Blocking does not erase saved messages.
- **Restore to room list:** press `H` in the veranda, select the hidden room, press `P`, and restore it. Its alias is kept. Press `H` again for the ordinary list.

Personal room settings require Engawa v0.9.0 or later. Older nodes keep their original room list and shortcuts; the plugin does not map `P` or `H` for them.

## Controls

| Where | Key | Action |
| --- | --- | --- |
| Veranda | `Enter` on a room | Join the room shown on that line. Its history policy appears before you enter. |
| Veranda | `c` | Choose a history policy, type a room name, and press `Enter` to create and join. |
| Veranda | `H` | Switch between the ordinary list and hidden rooms. `Enter` can open a muted room, but not a blocked one. |
| Room list, hidden list, or room | `P` | View the official name and ID, set a private alias, mute, block, or restore this room. |
| Your own room | `R` / `D` | Rename / close the room for everyone. These owner actions are separate from `P`. |
| Room | `i` | Open a private scratch buffer in Insert mode to compose a message. |
| Message draft | `Enter` in Insert mode | Insert a line break. The composer grows with the draft and scrolls when full. |
| Message draft | `Enter` in Normal mode | Send the message. Press `Esc` first if typing. |
| Other prompts | `Enter` | Confirm, in Insert or Normal mode. |
| Draft | `Esc`, then `q` | Discard the draft. `Esc` alone switches to Normal mode for editing. |
| Room | `x` on your message | Withdraw it. Other participants' messages cannot be withdrawn by you. |
| Room | `m` on someone else's message | Mute or block that posting key in this room. Blocking requires a second confirmation. |
| Room | `M` | List local rules. Select a muted or blocked key to allow it, select a word to remove its filter, or add a literal word. |
| Room | `b` | Leave and return to the veranda. |
| Veranda or room | `q` | Close the Engawa window. Closing its last view ends the local session. |

The room list and conversation refresh automatically. You can read older lines, edit a draft, or work in another window without the plugin moving focus. The activity marker indicates recent activity, **not** a live user count. An empty room is still usable: you can join and be its first participant.

## Highlights

Colours come from `Engawa*` highlight groups linked to your colorscheme (`Title`, `Function`, `Diagnostic*`, `Comment`, ...), re-applied on `ColorScheme`, and never forced over your own definitions. Override any group, for example:

```lua
vim.api.nvim_set_hl(0, "EngawaAuthor1", { fg = "#ff8800" })
vim.api.nvim_set_hl(0, "EngawaSelected", { link = "Visual" })
```

See `:help engawa-highlights` for the full list. Rooms and messages use a stacked layout with fixed body alignment so long names, CJK text, emoji, and narrow windows stay aligned without truncating names. Status symbols (`●` active, `⊘` muted, `✗` blocked/offline) and the left rail (`│`) plus `You` marker on your own messages keep meaning without colour; customize self-message styling with `EngawaMineMessage` and `EngawaMineBar`.

## History and privacy

`:Engawa` uses the desktop node's `config.toml`; no Lua setting is needed for a handle. Set `[identity]`, `name = "ゆき"` and optionally `trip = true`, then reopen the session. Omit the section to post anonymously. A `◆` mark identifies the same signing key across rooms on this veranda, not a real-world person. A left rail (`│`) and `You` label mark your own messages.

- **Live only:** Messages already received stay in your session's memory when you switch rooms on a veranda. You won't receive new messages from rooms you've left. Closing the session discards the cache; the node doesn't save the text to SQLite.
- **With history:** When another peer has the history, you can sync its most recent 200 posts per room within seven days, across all authors. The desktop node can optionally keep more on this device (`[history] days` and `posts`); this doesn't increase what other peers can fetch.
- Each room belongs to one veranda and its history policy cannot change. Participants can record what they receive. Anonymity means no account or public real name, not IP anonymity. Withdrawal cannot erase screenshots or backups.
- Local rules are saved by the node for this profile, veranda and room. They aren't shared with peers. **Mute** hides a key's posts without changing stored or shared history. **Block** also discards incoming posts from that key and withholds its posts from peer history requests; it isn't a network ban and doesn't stop transport forwarding. Allowing the key reveals posts still held locally. Withdrawals are always honored.
- Word filters hide messages containing the exact, case-sensitive text in their **body**, not their author name. Removing a filter restores matching posts still held locally. Each room allows 32 distinct filters (1–96 UTF-8 bytes after trimming) and 128 muted or blocked keys in total. Rules target signing keys, not people; changing keys bypasses a key rule. Older nodes without local rules don't show these controls.
- Moderation-capable nodes also limit bursts from a single signing key in a room: up to 5 distinct posts per 10-second bucket and 30 per 10-minute bucket. The node uses signed UTC post times, not the time it receives a batch of history. This is a local limit, not a global quota per person.

The plugin starts `engawa serve --stdio` for this session and closes its stdin on cleanup. You do not have to run a server first. Requests go to its loopback HTTP address through `curl`, with the bearer token and request body passed via stdin rather than the command line. The chat and draft buffers have swap, undo and modelines disabled; no transcript file is written by the plugin. Other plugins, manual yanks, terminal capture, and your operating system are outside these guarantees.

## Development

Run the dashboard test without a node or network access. CI runs it on stable and nightly Neovim across Linux, macOS, and Windows:

```sh
git clone --depth=1 https://github.com/nvim-mini/mini.nvim deps/mini.nvim
nvim -u NONE -l scripts/run_tests.lua tests/engawa/test_dashboard.lua
```

To exercise the full chat flow, point `ENGAWA_BIN` at a real executable. Leave `ENGAWA_PEER` unset so the smoke fixture can select an isolated loopback network:

```sh
ENGAWA_BIN="$(command -v engawa)" nvim --headless -u NONE -l tests/smoke.lua
```

With a moderation-capable node, `ENGAWA_BIN="$(command -v engawa)" nvim --headless -u NONE -l tests/navigation.lua --moderation` exercises room-scoped moderation using a private loopback peer.

With a room-preference-capable node, `ENGAWA_BIN=/path/to/engawa nvim --headless -u NONE -l tests/navigation.lua --room-prefs` exercises a non-owner's local alias, hidden lists, stale confirmations, block/restore, and offline recovery using a temporary profile and a private loopback peer.

### Re-recording the demo GIF

`assets/demo.gif` is captured from the real Neovim UI against isolated loopback-only synthetic Engawa nodes — no user Neovim configuration, real conversations, credentials, or external network connections are used.

Prerequisites: `nvim` (0.10+), `engawa`, `curl`, `ttyd`, `ffmpeg`, `node` (22+), and Chrome, Chromium, or Edge (override paths with `ENGAWA_BIN` and `CHROME_BIN` if needed).

Run from the repository root:

```sh
node scripts/demo/record.mjs
```

How isolation, capture, optimization, and cleanup work:

- `scripts/demo/init.lua` starts `nvim --clean` with `runtimepath` restricted to this checkout and `$VIMRUNTIME`, clears `ENGAWA_INVITE_RELAY`, sets `ENGAWA_NO_AUTOUPDATE=1`, generates an ephemeral private veranda key in a temporary directory, binds a seed peer strictly to `127.0.0.1` loopback, and seeds synthetic messages (`hana`, `ren`, `yuki`).
- `scripts/demo/record.mjs` launches `ttyd` on `127.0.0.1` and drives the session in headless Chromium via Chrome DevTools Protocol, synchronizing each step on actual buffer state (opening `:Engawa`, selecting `#engawa-dev`, viewing the stacked chat, typing and sending a multiline message, and receiving a loopback reply).
- Frames are encoded to `assets/demo.gif` with two-pass FFmpeg palette optimization (`palettegen=stats_mode=diff` + `paletteuse=diff_mode=rectangle`, infinite loop).
- Temporary directories, loopback peer nodes, `ttyd`, and the headless browser are cleaned up automatically on exit or error. You can also launch the isolated fixture interactively with `nvim --clean -u scripts/demo/init.lua`.

#### Manual capture without the automated recorder

Use a terminal with an 18 px monospace font, a 1200×720 content area, and the
dark retrobox theme supplied by the fixture. Launch `nvim --clean -u scripts/demo/init.lua`
from the repository root. No browser, ttyd, Node.js, or FFmpeg is required.
Wait for the sample configuration buffer, then capture ten screenshots of the
same terminal content rectangle as `frame-00.png` through `frame-09.png`:

1. Initial sample configuration buffer.
2. Type `:Engawa` without pressing Enter.
3. Press Enter and wait for the room list.
4. Move with `j` or `k` to `#engawa-dev`.
5. Press Enter and wait for the stacked chat with the seeded own message.
6. Press `i` to open the composer.
7. Type `Just joined from :Engawa!`.
8. Press Enter and type `Multiline compose feels great @ren`.
9. Press Esc to switch to Normal mode.
10. Press Enter to send; wait for the reply `Welcome @yuki! Looks sharp from here.`

With ImageMagick, crop the screenshots to the common content area
(adjust the offset to match the terminal window if needed), assign delays in
centiseconds, optimize changed regions, and loop:

```sh
magick -delay 100 frame-00.png -delay 100 frame-01.png \
  -delay 150 frame-02.png -delay 100 frame-03.png \
  -delay 240 frame-04.png -delay 65 frame-05.png \
  -delay 120 frame-06.png -delay 170 frame-07.png \
  -delay 55 frame-08.png -delay 270 frame-09.png \
  -crop 1200x720+0+0 +repage -colors 256 -layers Optimize -loop 0 assets/demo.gif
```

Check a full loop for readability and confirm that the README image resolves.
Quit with `:qa!` to clean up the temporary profiles and delete the intermediate screenshots.
