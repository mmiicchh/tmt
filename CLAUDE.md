# tmt conventions

tmt is a minimal macOS terminal whose tabs are tmux sessions. tmux owns the sessions; tmt shows them.
Keep it small: prefer removing a feature to adding an option.

## Layers

- `Sources/tmt/Core` knows tmux and the sidebar's state. It imports Foundation and Combine only,
  never AppKit or SwiftUI, and shows nothing to the user.
- `Sources/tmt/Control` is the socket protocol. It imports Foundation only and reaches the app
  through `Model` and the operations the app hands it.
- `Sources/tmt/UI` is windows, views, dialogs and the terminal. It calls the model; it holds no rules.
- `App.swift` and `main.swift` put the parts together.
- `dev` holds the scripts that build, check and release tmt, and what they package.

A rule about sessions or tabs belongs in `Model`. The window, the dialogs and the control socket
all go through the same `Model` operations, so that each rule exists once.

## Code

- A `Model` operation does the whole job or throws a `Refusal` and changes nothing. The message
  is written for the person or program that asked.
- Sessions are addressed by tmux's session id internally and by name at the edges (UI, socket).
- Setting names live in `Prefs.Key`. Do not spell one as a string anywhere else.
- No protocols, dependency injection or view models until a second implementation exists.
- AppKit setup goes in short named functions, not one long launch method.
- A comment says only what the code cannot: why, or a fact from outside it. Two lines at most.
- The deployment target is macOS 14. Typed throws in stored closures need macOS 15, so stored
  operations use plain `throws`.

## Checking a change

    swift test       # unit tests; the live ones use their own tmux server (tmux -L tmt-tests)
    dev/smoke.sh     # drives a debug copy end to end over the control socket

Never test against the user's real tmux server or the normal copy of tmt. `tmt --debug` has its
own settings, socket and tmux server and does not take the keyboard. A new behaviour gets a unit
test, and a smoke check when it is visible over the socket.

## Driving a debug copy

You cannot click a window or look at the screen. The debug copy gives you both over its socket:

    tmt --debug ctl '{"op":"state"}'                                       # what the sidebar holds
    tmt --debug ctl '{"op":"event","type":"leftMouseDown","x":60,"y":80}'  # half a click; leftMouseUp ends it
    tmt --debug ctl '{"op":"event","type":"keyDown","key_code":18,"characters":"1","modifiers":["command"]}'
    tmt --debug ctl '{"op":"type","text":"ls\n"}'                          # typing
    tmt --debug ctl '{"op":"shot","path":"/tmp/tmt.png"}'                  # a picture of each open window

`x` and `y` are points from the window's top left corner. `docs/control.md` lists every operation,
and `dev/smoke.sh` shows them in use. After a change to the UI, take a picture and look at it.

## Writing

READMEs and docs start with the problem, use full sentences and active voice, and keep to the
main points. `docs/control.md` is the contract for other programs: change it with the protocol.
