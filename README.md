# tmt (TMux Terminal)

tmt is an opinionated macOS terminal for tmux-heavy workflows. It suits work where several
coding agents (Codex, Claude) each run in a tmux session, which keeps them organized and
persistent. [Vesta](https://github.com/vestaterm/Vesta) largely inspired it.

Work spread over many tmux sessions is hard to follow. A terminal shows one session at a time,
and the others run out of sight. tmt puts the sessions you choose in a vertical sidebar with a
live preview of each, so you can watch all of them and switch with one click.

![tmt with two groups of sessions in the sidebar and a panel showing more of one session](assets/screenshot.png)

tmux owns the sessions, their windows and their persistence. tmt only shows them.

## What it does

- Shows the tmux sessions you choose as tabs in a sidebar, each with a live preview. A mark
  tells you which sessions are printing and which have news.
- Groups the tabs automatically by name: `WEB-0` and `WEB-1` go into a group `WEB`. A regular
  expression in Settings decides what the group is.
- Keeps the Mac awake while it runs, as `caffeinate` does.
- Takes commands from other programs over a control socket.

## Install

    brew install mmiicchh/tap/tmt-terminal

This installs tmt.app, the `tmt` command and tmux. tmt needs macOS 14 or later. It is built for
Apple Silicon and Intel Macs, and tested on Apple Silicon only.

## Philosophy

tmt is minimal on purpose. It does not replace the tools you already run; it lets each of them
do its job.

- **tmux keeps the state.** Sessions, windows, panes and persistence are tmux's. tmt has no
  session daemon and no splits. When tmux no longer has a session, tmt drops its tab.
- **Your hotkey tool binds the keys.** tmt has no global hotkey. Bind
  `tmt ctl '{"op":"activate","toggle":true}'` in Karabiner or any other launcher.

## Settings

- tmt uses your Ghostty config for fonts and colors. `~/.config/tmt/config` overrides it.
- tmt has a few settings of its own under Settings (Cmd+,).

## Control

Other programs can drive tmt over a local socket, and `tmt ctl` does the same from a shell.
[docs/control.md](docs/control.md) describes the protocol.

## Build from source

You need tmux, Xcode, `brew install zig` and `xcodebuild -downloadComponent MetalToolchain`.

    dev/build-engine.sh  # once: builds the terminal engine from Ghostty's source (several minutes)
    dev/build-app.sh     # builds tmt.app
    swift run tmt        # or run it without building the app

tmt.app carries its own terminfo and themes, so it does not need Ghostty.app installed.
tmt does not start inside a tmux session: from a tmux pane, open it with `open tmt.app`.

    swift test           # unit tests; they use a tmux server of their own
    dev/smoke.sh         # starts a debug copy of tmt and checks it end to end

## Developing with an agent

A coding agent cannot click a window or look at the screen. `tmt --debug` starts a separate copy
of tmt that an agent can click, type into and take pictures of while you use your own.
[CLAUDE.md](CLAUDE.md) says how.

## Credits

The terminal engine is libghostty, built from Ghostty's source. The key handling follows
Ghostty's macOS app (MIT).

## License

tmt is released under the [MIT license](LICENSE).
