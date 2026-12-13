#!/bin/sh
# Build the GL UI view: join the shared core and the GL wrapper into the one
# file GL evaluates, syntax-check it, then gzip it (no timestamp, so the output
# is reproducible) to where GL serves views from.
#   tools/build-ui.sh           build files/www/views/gl-sdk4-ui-tsdevices.common.js.gz
#   tools/build-ui.sh --check   fail if the committed .gz is out of date (CI)
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CORE="$ROOT/ui/core/core.js"
WRAP="$ROOT/ui/gl/wrapper.js"
OUT="$ROOT/files/www/views/gl-sdk4-ui-tsdevices.common.js.gz"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# One expression: the wrapper (a function) called with the core. The comment
# header of each file stays, so the served file is readable.
{
	echo "/* Tailscale Devices for GL.iNet: GL wrapper + shared UI core. Built by tools/build-ui.sh from ui/gl/wrapper.js and ui/core/core.js. */"
	echo "("
	cat "$WRAP"
	echo ")("
	cat "$CORE"
	echo ")"
} > "$TMP/view.js"

# GL eval()s the file; it must be one expression that yields the component.
node -e '
const src = require("fs").readFileSync(process.argv[1], "utf8");
const c = eval(src);
if (!c || typeof c.render !== "function" || typeof c.mounted !== "function")
  throw new Error("view does not evaluate to a component");
console.log("view ok:", c.name);
const core = eval(require("fs").readFileSync(process.argv[2], "utf8"));
if (typeof core.mount !== "function") throw new Error("core does not export mount()");
console.log("core ok");
' "$TMP/view.js" "$CORE"
python3 -c 'import json,sys; json.load(open(sys.argv[1])); print("menu json ok")' "$ROOT/files/usr/share/oui/menu.d/tsdevices.json"

if [ "${1:-}" = "--check" ]; then
	# compare content, not bytes: gzip output differs between gzip versions
	gzip -dc "$OUT" | cmp - "$TMP/view.js" || { echo "out of date: run tools/build-ui.sh and commit the .gz" >&2; exit 1; }
	echo "built page is up to date"
	exit 0
fi

mkdir -p "$(dirname "$OUT")"
gzip -9 -n -c "$TMP/view.js" > "$OUT"
echo "built $(basename "$OUT") ($(wc -c < "$OUT" | tr -d ' ') bytes)"
