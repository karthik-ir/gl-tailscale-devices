#!/bin/sh
# Build the web pages of every host from the shared core and each host's
# wrapper, syntax-check them, and write them into files/ (where the package
# takes them from):
#   GL    ui/gl/wrapper.js   -> files/usr/share/ts-devices/ui/gl/view.js.gz
#   LuCI  ui/luci/wrapper.js -> files/usr/share/ts-devices/ui/luci/view.js
# gzip uses no timestamp, so the output is reproducible.
#   tools/build-ui.sh           build
#   tools/build-ui.sh --check   fail if a committed page is out of date (CI)
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CORE="$ROOT/ui/core/core.js"
STAGE="$ROOT/files/usr/share/ts-devices/ui"
GL_OUT="$STAGE/gl/view.js.gz"
LUCI_OUT="$STAGE/luci/view.js"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# GL eval()s the file; it is one expression: the wrapper (a function) called
# with the core.
{
	echo "/* Tailscale Devices for GL.iNet: GL wrapper + shared UI core. Built by tools/build-ui.sh from ui/gl/wrapper.js and ui/core/core.js. */"
	echo "("
	cat "$ROOT/ui/gl/wrapper.js"
	echo ")("
	cat "$CORE"
	echo ")"
} > "$TMP/gl.js"

# LuCI runs a view as a function body: require lines, the core, the wrapper.
{
	echo "/* Tailscale Devices for LuCI: shared UI core + LuCI wrapper. Built by tools/build-ui.sh from ui/core/core.js and ui/luci/wrapper.js. */"
	echo "'use strict';"
	echo "'require view';"
	echo "'require rpc';"
	echo "'require ui';"
	echo
	echo "var TsDevicesUI = "
	cat "$CORE"
	echo ";"
	echo
	cat "$ROOT/ui/luci/wrapper.js"
} > "$TMP/luci.js"

node -e '
const fs = require("fs");
const [gl, luci, core] = process.argv.slice(1).map(f => fs.readFileSync(f, "utf8"));
const c = eval(gl);
if (!c || typeof c.render !== "function" || typeof c.mounted !== "function") throw new Error("GL view is not a component");
console.log("GL view ok:", c.name);
if (typeof eval(core).mount !== "function") throw new Error("core does not export mount()");
console.log("core ok");
// run the LuCI view the way its loader does, with stand-ins for the LuCI classes
const declared = [];
const v = new Function("view", "rpc", "ui", "E", luci)(
  { extend: o => o },
  { declare: o => { declared.push(o.method); return () => Promise.resolve({}); } },
  { addNotification() {} },
  () => ({}));
if (!v || typeof v.render !== "function") throw new Error("LuCI view does not return a view class");
console.log("LuCI view ok, rpc methods:", declared.join(","));
' "$TMP/gl.js" "$TMP/luci.js" "$CORE"
for j in "$STAGE/gl/menu.json" "$STAGE/luci/menu.json" "$STAGE/luci/acl.json"; do
	python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$j"
done
echo "menu and access-list json ok"

if [ "${1:-}" = "--check" ]; then
	# compare content, not bytes: gzip output differs between gzip versions
	gzip -dc "$GL_OUT" | cmp - "$TMP/gl.js" && cmp "$LUCI_OUT" "$TMP/luci.js" ||
		{ echo "out of date: run tools/build-ui.sh and commit the results" >&2; exit 1; }
	echo "built pages are up to date"
	exit 0
fi

gzip -9 -n -c "$TMP/gl.js" > "$GL_OUT"
cp "$TMP/luci.js" "$LUCI_OUT"
echo "built $(basename "$GL_OUT") ($(wc -c < "$GL_OUT" | tr -d ' ') bytes) and $(basename "$LUCI_OUT") ($(wc -c < "$LUCI_OUT" | tr -d ' ') bytes)"
