#!/bin/sh
# Capture a read-only snapshot of the router state, used to prove the plugin
# only adds its own objects and leaves GL / Tailscale untouched.
#   usage: tools/snapshot.sh <name> [router]
set -eu
NAME=${1:?snapshot name}
ROUTER=${2:-root@192.168.8.1}
OUT="$(cd "$(dirname "$0")/.." && pwd)/snapshots/$NAME"
mkdir -p "$OUT"

# A failing command (e.g. tailscale stopped) is a state worth recording, not
# a reason to abort the snapshot.
r() { ssh -o BatchMode=yes -o ConnectTimeout=5 -o LogLevel=ERROR "$ROUTER" "$1" 2>/dev/null || true; }

r 'ip -4 rule'                               > "$OUT/ip-rule.txt"
r 'ip -6 rule'                               > "$OUT/ip6-rule.txt"
r 'ip -4 route show table all | grep -v -e "^broadcast" -e "^local"' > "$OUT/routes.txt"
r 'nft -s list tables'                       > "$OUT/nft-tables.txt"
# Stateless dump (no counters); tailscale's own chains are included so any
# change to them would show up too.
r 'nft -s list ruleset'                      > "$OUT/nft-ruleset.txt"
r 'for c in /etc/config/*; do echo "### $c"; uci export "$(basename "$c")"; done' > "$OUT/uci.txt"
# Every file that differs from the firmware image lives in the overlay.
r 'cd /overlay/upper && find . -xdev -type f | sort | xargs md5sum' > "$OUT/overlay-md5.txt"
r 'find /overlay/upper -xdev \( -type l -o -type d \) | sort'        > "$OUT/overlay-tree.txt"
# Tailscale prefs: keep only routing-relevant fields (no identity data).
r 'tailscale debug prefs | grep -e RouteAll -e ExitNode -e AdvertiseRoutes -A3 -e NoSNAT -e NetfilterMode -e WantRunning' > "$OUT/tailscale-prefs.txt"
r 'tailscale debug prefs | grep -v -e LoginName -e DisplayName -e ProfilePic | md5sum' > "$OUT/tailscale-prefs.md5"

echo "snapshot written to snapshots/$NAME ($(ls "$OUT" | wc -l | tr -d ' ') files)"
