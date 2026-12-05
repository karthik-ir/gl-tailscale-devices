#!/bin/sh
# Build the GL UI view: syntax-check, then gzip (no timestamp, so the output
# is reproducible) to where GL serves views from.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/ui/tsdevices.view.js"
OUT="$ROOT/files/www/views/gl-sdk4-ui-tsdevices.common.js.gz"

# GL eval()s the file; it must be one expression that yields the component.
node -e '
const src = require("fs").readFileSync(process.argv[1], "utf8");
const c = eval(src);
if (!c || typeof c.render !== "function") throw new Error("view does not evaluate to a component");
console.log("view ok:", c.name, "methods:", Object.keys(c.methods).join(","));
' "$SRC"
python3 -c 'import json,sys; json.load(open(sys.argv[1])); print("menu json ok")' "$ROOT/files/usr/share/oui/menu.d/tsdevices.json"

mkdir -p "$(dirname "$OUT")"
gzip -9 -n -c "$SRC" > "$OUT"
echo "built $(basename "$OUT") ($(wc -c < "$OUT" | tr -d ' ') bytes)"
