# Controlling tmt from another program

tmt listens on a Unix socket so that scripts, a task manager or a coding agent can drive its
sidebar. The socket controls tmt, not tmux. To create a session with a particular command or
to end one, use `tmux` itself; tmt follows what tmux reports.

## The socket

    ~/Library/Application Support/tmt/control.sock

Only your user can read and write it. Any program running as you can therefore drive tmt,
which is the same trust tmux gives its own socket.

Only one tmt runs at a time. Starting it again brings the running one forward.

## The protocol

Send one JSON object on one line. tmt answers with one JSON object on one line. A connection
can carry any number of requests.

    → {"op":"session","name":"food","selected":true}
    ← {"ok":true}

A request tmt cannot carry out is refused, and the answer says why:

    ← {"error":"There is no tmux session named “food”.","ok":false}

Every answer has `ok`. Only a refusal has `error`.

## Operations

| `op` | Other fields | Effect |
|---|---|---|
| `state` | | Changes nothing and reports the sidebar. See below. |
| `peek` | `sort` (optional) | Changes nothing and reports the sidebar with each tab's rows and times. See below. |
| `sort` | `by` | Orders the tabs as the switch in the title bar does: `flat` (the user's own order), `grouped`, `input` (typed into last comes first) or `output` (printed last comes first). |
| `session` | `name`, and how it should be | Makes one session as described. See below. |
| `clear` | | Empties the sidebar. The tmux sessions keep running. |
| `activate` | `toggle` (optional) | Brings the tmt window to the front. With `"toggle":true`, a tmt that is already in front goes back to the app that was in front before it. |

### `state`

    → {"op":"state"}
    ← {"ok":true,"protocol":1,"sessions":[{"name":"api","selected":true},{"name":"worker"}]}

`sessions` are the tabs from top to bottom, in the order chosen in the app. Each entry has the fields a `session` request
takes, so it can be sent back as one. `selected` appears only on the session that is on screen.

An entry also says what its tab has to tell, which tmt works out and a request cannot set.
`"working":true` means the session's active window printed in the last few seconds.
`"unread":true` means it printed since the user last had the tab on screen, and is quiet now.
The session on screen has neither.
`protocol` is the version of this protocol.

tmt reports only its own sidebar. For every session tmux has, ask tmux: `tmux list-sessions`.

### `peek`

`peek` is for reading the sidebar somewhere else, such as a terminal on another device.

    → {"op":"peek"}
    ← {"ok":true,"order":"grouped","sessions":[{"name":"WEB-0","group":"WEB","unread":true,
       "printed":1797550351,"typed":1797543120,"rows":["Tests passed","Done."]}]}

An entry has what `state` says of the tab, and also:

| Field | Meaning |
|---|---|
| `group` | The tab's group. Only the order `grouped` has groups. |
| `printed` | When the session's active window last printed, in seconds since 1970. |
| `typed` | When the user last typed, pasted or dropped something into the tab's terminal in tmt, in seconds since 1970. tmt counts this itself and keeps it between runs, so the field is missing until the user types there, and input from elsewhere does not count. |
| `pin` | The line the tab shows under its name, when Settings pins one and the screen has it. |
| `rows` | The rows the tab's card shows. |

`order` is the order of the answer. It is the sidebar's, which the operation `sort` chooses,
unless the field `sort` names another for this answer alone.

### `session`

A `session` request describes one session, and tmt makes it so. Naming a session makes it a
tab. Sending the same request twice changes nothing the second time.

| Field | Meaning |
|---|---|
| `name` | The tmux session. Required. |
| `new_name` | Renames the session. |
| `selected` | `true` shows this tab. `false` hides it if it is the one showing. |
| `create` | `true` creates the tmux session if it does not exist. Without it, tmt refuses a session that tmux does not have. |
| `remove` | `true` takes the tab out of the sidebar. The tmux session keeps running. It goes with `name` only. |

A new tab goes to the bottom of the sidebar. Sessions are always named, never numbered. tmt
notices within a second when a session is created, renamed or ended in tmux.

### Several requests as one

A line can also be a list of requests. tmt carries them out in order, with nothing else in
between, and answers with a list: one answer per request. This opens a project's sessions in
a fixed order and reports the result:

    → [{"op":"clear"},
       {"op":"session","name":"api","create":true,"selected":true},
       {"op":"session","name":"worker","create":true},
       {"op":"state"}]
    ← [{"ok":true},{"ok":true},{"ok":true},{"ok":true,"protocol":1,"sessions":[…]}]

tmt stops at the first request it refuses. What the earlier requests did stays done, and each
later request is answered with the error `skipped`.

    ← [{"ok":true},{"error":"There is no tmux session named “api”.","ok":false},{"error":"skipped","ok":false},{"error":"skipped","ok":false}]

## From the command line

`tmt ctl` sends one request or one list, written as JSON, and prints the answer. An operation
without other fields can be given by its name alone.

    tmt ctl state
    tmt ctl '{"op":"session","name":"food","selected":true}'
    tmt ctl '[{"op":"clear"},{"op":"session","name":"food"}]'

It exits with 0 when the request was done, 1 when tmt refused it or any request of a list,
and 2 when tmt is not running. A word after `tmt` that is no command is refused with 64.

`tmt peek` lets you look into the sessions open in tmt from another terminal, for example over
SSH. It sends a `peek` request and prints the answer as text: for each session a line with its
name, then its mark and how long ago it printed and was typed into, its pinned line and its
latest lines, cut at the terminal's width.

    tmt peek                  # the sidebar, in its own order
    tmt peek --sort output    # this once, the session that printed last comes first
    watch -n2 tmt peek        # prints again every two seconds, until Ctrl+C

It exits as `tmt ctl` does. For more of one session, attach to it: `tmux attach -t WEB-0`.

## Testing a build: `tmt --debug`

`tmt --debug` starts a second copy for testing. It shares nothing with the normal one: it has
its own settings and tab list, its own socket (`debug.sock` in the same folder) and its own
tmux server (`tmux -L tmt-debug`). Its window opens behind the others and never takes the
keyboard. `tmt --debug ctl ...` talks to it.

A debug copy also accepts these operations:

| `op` | Other fields | Effect |
|---|---|---|
| `shot` | `path` | Writes a picture of the main window to `path`, and of any other open window to the same path with a number before the extension. |
| `event` | `type`, and what that type needs | Delivers one mouse or key event to the main window. |
| `type` | `text` | Types the text into whatever has the focus in the main window. |
| `panel` | `name`, `y` (optional) | Opens the panel that shows more of a tab's screen, as resting the pointer on its card does. `y` is where that card's top would be, in points below the window's. |
| `link` | `x`, `y` | Answers with `choices`: what a right click at that point of the window would offer, as a list of titles. The list is empty where the click would go to the session. |
| `refuse` | `text` | Shows the text at the sidebar's bottom, as tmt shows why it refused a click or a drag. |
| `quit` | | Stops the copy. |

An event carries the fields of AppKit's `NSEvent`:

| `type` | Needs | Notes |
|---|---|---|
| `leftMouseDown`, `leftMouseUp`, `leftMouseDragged`, `rightMouseDown`, `rightMouseUp` | `x`, `y` | In points from the window's top left corner. A click is a `leftMouseDown` and a `leftMouseUp`. |
| `keyDown`, `keyUp` | `key_code`, `characters` | The terminal reads the key code and the menu bar reads the characters, so give both. |

`modifiers` is optional: a list of `command`, `shift`, `control` and `option`. A `keyDown` goes
to the menu bar first, as a real key does. This one is ⌘2 and selects the second tab:

    tmt --debug ctl '{"op":"event","type":"keyDown","key_code":19,"characters":"2","modifiers":["command"]}'

`dev/smoke.sh` uses these operations to check a build end to end.
