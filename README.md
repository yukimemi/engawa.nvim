# <img src="https://raw.githubusercontent.com/yukimemi/engawa/main/assets/icon.svg" alt="" width="32" height="32"> engawa.nvim

Join an anonymous public chat room without leaving Neovim. Run `:Engawa` to open the lobby in a split, move to a room with `j` / `k`, and press `Enter` to join. Browser users running `engawa web` join the same rooms.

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

## Controls

| Where | Key | Action |
| --- | --- | --- |
| Lobby | `Enter` on a room | Join the room shown on that line. Its history policy appears before you enter. |
| Lobby | `c` | Choose a history policy, type a room name, and press `Enter` to create and join. |
| Room | `i` | Open a private scratch buffer in Insert mode to compose a message. |
| Draft | `Enter` | Send (or create the room), in Insert or Normal mode. |
| Message draft | `Ctrl-J` in Insert mode | Insert a line break without sending. |
| Draft | `Esc`, then `q` | Discard the draft. `Esc` alone switches to Normal mode for editing. |
| Room | `x` on your message | Withdraw it. Other participants' messages cannot be withdrawn by you. |
| Room | `b` | Leave and return to the lobby. |
| Lobby or room | `q` | Close the Engawa window. Closing its last view ends the local session. |

The lobby and conversation refresh automatically. You can read older lines, edit a draft, or work in another window without the plugin moving focus. The activity marker indicates recent activity, **not** a live user count. An empty room is still usable: you can join and be its first participant.

## History and privacy

`:Engawa` uses the desktop node's `config.toml`; no Lua setting is needed for a handle. With a node that supports handles, set `[identity]`, `name = "ゆき"` and optionally `trip = true` in that section, then reopen the session. Omit the section to post as `名無しさん`. A `◆` mark identifies the same signing key across rooms on this veranda, not a real-world person. The separate `自分` column marks only your own messages.

- **その場だけ** (live only): the node keeps received messages in memory while you are in the room; it does not save their text to SQLite.
- **あとから読める** (retained): participating nodes can keep up to 200 messages per room for up to seven days. Past messages arrive when a peer with that history is available; the displayed list is what your node has received, not a complete archive.
- The room's history policy cannot be changed. Rooms are public, and anonymity here means no account or public real name, not IP anonymity. Withdrawal asks other clients to remove a message; it cannot erase screenshots or copies.

The plugin starts `engawa serve --stdio` for this session and closes its stdin on cleanup. You do not have to run a server first. Requests go to its loopback HTTP address through `curl`, with the bearer token and request body passed via stdin rather than the command line. The chat and draft buffers have swap, undo and modelines disabled; no transcript file is written by the plugin. Other plugins, manual yanks, terminal capture, and your operating system are outside these guarantees.

## Development

Run the dashboard test without a node or network access. CI runs it on stable and nightly Neovim across Linux, macOS, and Windows:

```sh
git clone --depth=1 https://github.com/nvim-mini/mini.nvim deps/mini.nvim
nvim -u NONE -l scripts/run_tests.lua tests/engawa/test_dashboard.lua
```

To exercise the full chat flow, point `ENGAWA_BIN` at a real executable. Leave `ENGAWA_PEER` unset to keep the smoke test off the public lobby:

```sh
ENGAWA_BIN="$(command -v engawa)" nvim --headless -u NONE -l tests/smoke.lua
```
