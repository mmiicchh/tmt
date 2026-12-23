#!/bin/bash
# Checks a build end to end. Starts a debug copy of tmt, which has its own settings, control
# socket and tmux server and never takes the keyboard, then drives it over the socket and
# compares its answers. Exits 0 when every check passed.
set -uo pipefail
cd "$(dirname "$0")/.."
swift build 2>&1 | tail -1; [ "${PIPESTATUS[0]}" -eq 0 ] || exit 1     # never check a stale binary

tmt() { .build/debug/tmt --debug "$@"; }
tmux() { command tmux -L tmt-debug "$@"; }
# Requests are JSON. These write the common ones: session <name> [more fields],
# mouse <type> <x> <y>, and key <key code> <characters> [modifiers]. session and key ask for
# the state in the same request, because a command only answers that it was done.
session() { tmt ctl "[{\"op\":\"session\",\"name\":\"$1\"${2:-}},{\"op\":\"state\"}]"; }
mouse() { tmt ctl "{\"op\":\"event\",\"type\":\"$1\",\"x\":$2,\"y\":$3}"; }
key() { tmt ctl "[{\"op\":\"event\",\"type\":\"keyDown\",\"key_code\":$1,\"characters\":\"$2\",\"modifiers\":[${3:-}]},{\"op\":\"state\"}]"; }
# Whether the debug copy holds macOS's "do not sleep" request, as pmset reports it.
awake() { pmset -g assertions | grep -c "pid $(pgrep -f 'tmt --debug$')(.*PreventUserIdleSystemSleep"; }
click() { mouse leftMouseDown "$1" "$2" >/dev/null; mouse leftMouseUp "$1" "$2" >/dev/null; sleep 0.5; }
cup() { click 190 16; }         # the switches left of "+"
boxes() { click 166 16; }
shots=$(mktemp -d)
failed=0

check() {   # check <what> <text the answer must contain> <answer>
  if [[ "$3" == *"$2"* ]]; then echo "ok    $1"; else echo "FAIL  $1"; echo "        wanted: $2"; echo "        got:    $3"; failed=1; fi
}
start() {   # start [a command to start it under]
  "$@" .build/debug/tmt --debug >/dev/null 2>&1 &
  for _ in $(seq 50); do tmt ctl state >/dev/null 2>&1 && return; sleep 0.1; done
  echo "FAIL  tmt did not start"; exit 1
}
clean() { tmt ctl quit >/dev/null 2>&1; tmux kill-server 2>/dev/null; defaults delete tmt-debug >/dev/null 2>&1; }
trap clean EXIT
clean; sleep 0.3

start
check "starts empty"                    '"sessions":[]'                     "$(tmt ctl state)"
check "a list creates and selects"      '[{"name":"b"},{"name":"d","selected":true}]' "$(tmt ctl '[{"op":"session","name":"b","create":true},{"op":"session","name":"d","create":true,"selected":true},{"op":"state"}]')"
check "a refusal says why"              'There is no tmux session named'    "$(session nope)"

mouse leftMouseDown 100 70 >/dev/null; mouse leftMouseUp 100 70 >/dev/null; sleep 0.5
check "a click on the first card selects it" '{"name":"b","selected":true}'               "$(tmt ctl state)"
tmt ctl '{"op":"type","text":"tmt-smoke"}' >/dev/null
for _ in $(seq 50); do tmux capture-pane -p -t b: | grep -q tmt-smoke && break; sleep 0.1; done
check "typing reaches the session"      'tmt-smoke'                         "$(tmux capture-pane -p -t b:)"
key 12 q >/dev/null; key 12 q >/dev/null
for _ in $(seq 50); do tmux capture-pane -p -t b: | grep -q tmt-smokeqq && break; sleep 0.1; done
check "key presses reach the session"   'tmt-smokeqq'                       "$(tmux capture-pane -p -t b:)"
key 32 u '"control"' >/dev/null
for _ in $(seq 50); do tmux capture-pane -p -t b: | grep -q tmt-smoke || break; sleep 0.1; done
check "so does a key with Control"      '0'                                 "$(tmux capture-pane -p -t b: | grep -c tmt-smoke)"

cup
check "the cup keeps the Mac awake"     '1'                                 "$(awake)"
cup
check "and lets it sleep again"         '0'                                 "$(awake)"
cup

tmux new-session -d -s WEB-1; tmux new-session -d -s WEB-0
session WEB-1 >/dev/null; session WEB-0 >/dev/null
boxes
check "grouping sorts the tabs"         '[{"name":"WEB-0"},{"name":"WEB-1"},{"name":"b","selected":true},{"name":"d"}]' "$(tmt ctl state)"
click 60 47
check "a click on a group's name folds it" 'WEB'                            "$(defaults read tmt-debug folded)"
tmt ctl "{\"op\":\"shot\",\"path\":\"$shots/groups.png\"}" >/dev/null
check "⌘2 selects in the folded group"  '{"name":"WEB-1","selected":true}'   "$(key 19 2 '"command"')"
check "which opens it"                  '()'                                "$(defaults read tmt-debug folded | tr -d '\n ')"
boxes
check "without grouping the order stays" '[{"name":"WEB-0"},{"name":"WEB-1","selected":true},{"name":"b"},{"name":"d"}]' "$(tmt ctl state)"

# WEB-0 prints last. tmux counts in seconds, so each step waits for the next one.
sleep 1.1; tmux send-keys -t WEB-0: 'echo latest' Enter; sleep 1.1; session b ',"selected":true' >/dev/null; sleep 1.1
check "peek follows the sidebar's order" '"order":"flat"'                   "$(tmt ctl peek)"
sortby() { tmt ctl "{\"op\":\"sort\",\"by\":\"$1\"}"; }
check "sort chooses the order"           '"order":"input"'                  "$(sortby input >/dev/null; tmt ctl peek)"
check "and refuses one it does not know" '“by” is one of'                   "$(sortby newest)"
tmt ctl quit >/dev/null; sleep 0.5; defaults write tmt-debug pinLine -string '^#[0-9]+ '; start     # the socket does not set it
check "sorted by input, the tab typed into in the last run is still first" '[{"name":"b","selected":true}' "$(tmt ctl state)"
sleep 0.5; tmt ctl "{\"op\":\"shot\",\"path\":\"$shots/input.png\"}" >/dev/null
check "tmt peek prints the sidebar"      '── b ─'                           "$(tmt peek | head -1)"
sleep 1.1; tmux send-keys -t WEB-0: 'clear; echo "#7 pinned"' Enter     # attaching to b at the start made it print
for _ in $(seq 300); do tmt ctl peek | grep -q '"pin"' && break; sleep 0.1; done     # a shell may take seconds to start
check "a line that Settings pins is the tab's pin" '"pin":"#7 pinned"'      "$(tmt ctl peek)"
# b printed when tmt attached to it, perhaps later than WEB-0 began. WEB-0 prints on until b has been quiet for long enough.
sortby output >/dev/null
for _ in $(seq 20); do tmt peek | head -1 | grep -q WEB-0 && break; tmux send-keys -t WEB-0: 'echo more' Enter; sleep 1; done
check "sorted by output, the session that prints is first" 'WEB-0'          "$(tmt peek | head -1)"
check "tmt peek prints a tab's pin"      '#7 pinned'                        "$(tmt peek)"
sortby input >/dev/null
# What a right click would offer; the menu itself would hold the answer back. A debug copy opens nothing.
offer() { tmt ctl '{"op":"link","x":420,"y":15}'; }
tmux send-keys -t b: "clear; echo see-this https://example.com/a/long/address/for/the/check" Enter
for _ in $(seq 300); do offer | grep -q 'Open Link' && break; sleep 0.1; done
check "a right click on a link offers to open it" '"choices":["Open Link"'   "$(offer)"
tmux set -g mouse off
for _ in $(seq 100); do offer | grep -q 'Open Link' && break; sleep 0.1; done
check "also in a session that leaves the mouse alone" '"choices":["Open Link"' "$(offer)"
tmux set -g mouse on
tmux send-keys -t b: "clear; echo see-this $PWD/README.md and more words here" Enter
for _ in $(seq 100); do offer | grep -q 'Reveal' && break; sleep 0.1; done
check "and on a path that is there, to show it" '"choices":["Open","Reveal in Finder","Copy Path"]' "$(offer)"
tmux send-keys -t b: "clear; echo only some words that are no path at all in this row" Enter
for _ in $(seq 100); do offer | grep -q '"choices":\[\]' && break; sleep 0.1; done
check "and on other text it is the session's" '"choices":[]'                 "$(offer)"
check "a word that is no command is refused" 'There are ctl and peek. status 64' "$(tmt peak 2>&1 | tr '\n' ' '; echo "status ${PIPESTATUS[0]}")"
check "tmt peek takes an order for once" '══ WEB ═'                         "$(tmt peek --sort grouped | head -1)"
check "which leaves the sidebar's alone" '"order":"input"'                  "$(tmt ctl peek)"
check "and nothing else"                 'usage: tmt peek'                  "$(tmt peek nope 2>&1)"
boxes
# Only the names: by now the sessions have printed, and their marks depend on when.
check "a click on the order's button brings back the user's own order" 'WEB-0 WEB-1 b d ' "$(tmt ctl state | grep -o '"name":"[^"]*"' | cut -d'"' -f4 | tr '\n' ' ')"
session WEB-1 ',"selected":true' >/dev/null
session WEB-0 ',"remove":true' >/dev/null; session WEB-1 ',"remove":true' >/dev/null

check "⌘2 selects the second tab"        '{"name":"d","selected":true}'      "$(key 19 2 '"command"')"
check "⌘1 selects the first"             '{"name":"b","selected":true}'      "$(key 18 1 '"command"')"
mouse leftMouseDown 232 300 >/dev/null; mouse leftMouseDragged 300 300 >/dev/null; mouse leftMouseUp 300 300 >/dev/null; sleep 0.5
check "dragging the rule resizes the sidebar" '300'                         "$(defaults read tmt-debug sidebarWidth)"
check "refuses an event it does not know" 'There is no event'               "$(tmt ctl '{"op":"event","type":"wave"}')"
key 43 , '"command"' >/dev/null; sleep 0.5     # ⌘, opens Settings
tmt ctl "{\"op\":\"shot\",\"path\":\"$shots/tmt.png\"}" >/dev/null
check "pictures of both windows"        'groups.png input.png tmt.1.png tmt.png'             "$(cd "$shots" && echo *)"

sleep 3     # what a tab prints right after the selection left it is not news
tmux send-keys -t d: 'echo news' Enter
for _ in $(seq 30); do tmt ctl state | grep -q working && break; sleep 0.1; done
check "a tab that prints is working"    '{"name":"d","working":true}'       "$(tmt ctl state)"
sleep 4
check "and then has news"               '{"name":"d","unread":true}'        "$(tmt ctl state)"
tmt ctl "{\"op\":\"shot\",\"path\":\"$shots/marks.png\"}" >/dev/null
check "a debug copy opens the panel for a tab" '"ok":true'                 "$(tmt ctl '{"op":"panel","name":"d"}')"
sleep 0.5; tmt ctl "{\"op\":\"shot\",\"path\":\"$shots/peek.png\"}" >/dev/null
check "a debug copy shows a refusal"      '"ok":true'                 "$(tmt ctl '{"op":"refuse","text":"Tabs are sorted while they are grouped."}')"
sleep 0.5; tmt ctl "{\"op\":\"shot\",\"path\":\"$shots/refused.png\"}" >/dev/null
session d ',"selected":true' >/dev/null
check "until it is looked at"           '[{"name":"b","selected":true},{"name":"d"}]' "$(session b ',"selected":true')"

tmux kill-session -t d
check "drops a tab whose session ended" '"sessions":[{"name":"b","selected":true}]' "$(tmt ctl state)"

check "activate takes toggle"           '"ok":true'                         "$(tmt ctl '{"op":"activate","toggle":true}')"
tmt; check "a second copy leaves at once" '0'                               "$?"
tmt ctl quit >/dev/null; sleep 0.5
tmt ctl state >/dev/null 2>&1; check "quit stops it" '2'                    "$?"
start env -i HOME="$HOME"      # as from the Dock: no locale, no PATH
check "the next run restores the tabs"  '"sessions":[{"name":"b","selected":true}]' "$(tmt ctl state)"
check "and keeps the Mac awake again"   '1'                                 "$(awake)"

echo "pictures: $shots"
exit $failed
