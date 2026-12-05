#!/bin/sh
# Call a ts-devices RPC method through GL's /rpc endpoint, from the router
# itself (127.0.0.1 + "glinet" header is GL's built-in local access path).
#   usage: tools/rpc.sh <method> ['<json params>'] [object]
METHOD=$1
PARAMS=$2
OBJECT=$3
[ -n "$PARAMS" ] || PARAMS='{}'
[ -n "$OBJECT" ] || OBJECT=ts-devices
printf '{"jsonrpc":"2.0","id":1,"method":"call","params":["","%s","%s",%s]}' "$OBJECT" "$METHOD" "$PARAMS" |
	ssh -o BatchMode=yes -o LogLevel=ERROR root@192.168.8.1 \
	'curl -s -m 45 -H "glinet: 1" -H "Content-Type: application/json" --data-binary @- http://127.0.0.1/rpc'
echo
