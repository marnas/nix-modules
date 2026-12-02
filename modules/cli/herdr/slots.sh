# Fixed, tmux-style workspace numbers for herdr.
#
# Herdr numbers workspaces by position (1..n, no gaps) and does not persist
# display metadata, so the slot of each workspace lives here instead: a JSON map
# of workspace id -> slot. Workspace ids survive a server restart (they are
# saved in herdr's session.json), which keeps the numbers stable across restores.
#
#   herdr-slots go N   focus the workspace in slot N, creating it if missing
#                      (0 is slot 10, as on the keyboard)
#   herdr-slots sync   reconcile the map, (re)publish the sidebar "$slot" token
#                      and put the workspaces in slot order
#
# `sync` also runs periodically from the tab bar so that workspaces created by
# other means (worktrees, the mouse) get a number, and so the tokens come back
# after a restart.
herdr="${HERDR_BIN_PATH:-herdr}"
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/herdr"
state="$state_dir/slots.json"

mkdir -p "$state_dir"
[ -s "$state" ] || echo '{}' >"$state"

save() {
  tmp="$state.tmp.$$"
  cat >"$tmp" && mv -f "$tmp" "$state"
}

# Forget closed workspaces; give unnumbered ones the lowest free slot.
reconcile() {
  ids=$("$herdr" workspace list | jq -c '[.result.workspaces[].workspace_id]') || return 1
  jq -c --argjson ids "$ids" '
    with_entries(select(.key as $id | $ids | index($id)))
    | reduce $ids[] as $id (.;
        if has($id) then .
        else . + {($id): ([range(1; 1000)] - [.[]] | first)}
        end)
  ' "$state" | save
}

# Slot 10 is the 0 key (last on the number row), so it shows as "0".
publish() {
  jq -r 'to_entries[] | "\(.key) \(.value % 10)"' "$state" | while read -r id label; do
    # The workspace id must come first: herdr rejects it after the options.
    "$herdr" workspace report-metadata "$id" --source herdr-slots \
      --token "slot=$label" >/dev/null 2>&1 || true
  done
}

# Keep the sidebar in slot order. The CLI has no `workspace move`, so this
# talks to the socket API directly (newline-delimited JSON). Walking left to
# right, the workspace wanted at position i always sits at or after i, where
# herdr's insert_index is unambiguous.
reorder() {
  current=$("$herdr" workspace list | jq -c '[.result.workspaces[].workspace_id]') || return 0
  desired=$(jq -c 'to_entries | sort_by(.value) | map(.key)' "$state")
  [ "$current" != "$desired" ] || return 0
  python3 - "${HERDR_SOCKET_PATH:-$HOME/.config/herdr/herdr.sock}" "$current" "$desired" <<'PY' || true
import json
import socket
import sys

path, current, desired = sys.argv[1], json.loads(sys.argv[2]), json.loads(sys.argv[3])
desired = [workspace for workspace in desired if workspace in current]
for index, workspace in enumerate(desired):
    if current[index] == workspace:
        continue
    client = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    client.settimeout(2)
    client.connect(path)
    request = {
        "id": f"herdr-slots:{index}",
        "method": "workspace.move",
        "params": {"workspace_id": workspace, "insert_index": index},
    }
    client.sendall((json.dumps(request) + "\n").encode())
    client.recv(65536)
    client.close()
    current.remove(workspace)
    current.insert(index, workspace)
PY
}

case "${1:-}" in
  go)
    slot="${2:?usage: herdr-slots go N}"
    [ "$slot" != 0 ] || slot=10
    reconcile || exit 1
    id=$(jq -r --argjson slot "$slot" \
      'to_entries[] | select(.value == $slot) | .key' "$state")
    if [ -n "$id" ]; then
      "$herdr" workspace focus "$id" >/dev/null
    else
      id=$("$herdr" workspace create --focus | jq -r '.result.workspace.workspace_id')
      jq -c --arg id "$id" --argjson slot "$slot" '. + {($id): $slot}' "$state" | save
    fi
    publish
    reorder
    ;;
  sync)
    reconcile || exit 0
    publish
    reorder
    ;;
  *)
    echo "usage: herdr-slots go N | sync" >&2
    exit 2
    ;;
esac
