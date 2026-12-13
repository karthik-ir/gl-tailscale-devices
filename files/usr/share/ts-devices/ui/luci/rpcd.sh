#!/bin/sh
# rpcd exec plugin: exposes the ts-devices engine as the ubus object
# "ts-devices" for LuCI. It only passes calls to /usr/bin/ts-devices, which
# validates every value; request data reaches the engine as separate
# arguments, never as shell text.
#
# rpcd protocol: "list" prints the methods and their arguments (a sample value
# gives each argument's type); "call <method>" reads the arguments as JSON on
# stdin and prints the JSON reply.
CLI=/usr/bin/ts-devices
. /usr/share/libubox/jshn.sh

# the error shape the page already understands
fail() {
	json_init
	json_add_int err_code -1
	json_add_string err_msg "$1"
	json_dump
	exit 0
}

# relay the engine's JSON for a read-only command
read_json() {
	out=$("$CLI" "$1" --json 2>/dev/null) && case "$out" in
		'{'*) printf '%s\n' "$out"; return ;;
	esac
	fail "could not read $1"
}

case "$1" in
	list)
		echo '{"get_status":{},"get_devices":{},"set_device":{"mac":"str","policy":"str","name":"str"},"set_config":{"enabled":true,"default_policy":"str","tailnet_access":true,"router_direct":true,"killswitch":true}}'
		;;
	call)
		case "$2" in
			get_status) read_json status ;;
			get_devices) read_json devices ;;
			set_device)
				json_load "$(cat)"
				json_get_var mac mac
				json_get_var policy policy
				json_get_var name name
				if [ -n "$name" ]; then set -- "$mac" "$policy" "$name"; else set -- "$mac" "$policy"; fi
				out=$("$CLI" -q set "$@" 2>&1) || fail "${out:-failed}"
				echo '{}'
				;;
			set_config)
				json_load "$(cat)"
				set --
				for k in enabled default_policy tailnet_access router_direct killswitch; do
					json_get_type t "$k"
					[ -n "$t" ] || continue
					json_get_var v "$k"
					set -- "$@" "$k" "$v"
				done
				[ $# -gt 0 ] || fail "nothing to set"
				out=$("$CLI" -q option "$@" 2>&1) || fail "${out:-failed}"
				echo '{}'
				;;
			*) fail "unknown method" ;;
		esac
		;;
esac
