# How it works

[← Back to the README](../README.md)

Tailscale Devices is one shell script on the router, plus a web page and
two small adapters that let the router's admin panels call that script.
The script changes no settings except its own. It adds its own firewall
marks and routing rules next to the ones Tailscale already uses.

## Components

```mermaid
flowchart LR
    B([Browser]) --> GL["GL admin panel<br/>(oui-httpd)"]
    B --> LU["LuCI"]
    GL --> LA["Lua adapter<br/>ui/gl/rpc.lua"]
    LU --> RA["rpcd adapter<br/>ui/luci/rpcd.sh"]
    LA --> E["Engine<br/>/usr/bin/ts-devices"]
    RA --> E
    CLI(["ts-devices command"]) --> E
    INIT["Boot script<br/>/etc/init.d/ts-devices<br/>(boot, LAN/WAN up)"] --> E
    E -- writes --> OWN["Only its own things:<br/>/etc/config/ts_devices<br/>nft table inet ts_devices<br/>ip rules 5261–5264, 5280"]
    E -. reads .-> HOST["Router, GL and Tailscale:<br/>uci settings, client list,<br/>neighbour table, DHCP leases,<br/>tailscale status"]
```

| Part | What it does |
|---|---|
| **Engine** (`/usr/bin/ts-devices`) | All the logic: applies the rules, runs the health checks, lists devices, validates every input. `status --json` and `devices --json` feed the web page. |
| **Web page** (`ui/core/core.js`) | Plain JavaScript with no framework, shared by both admin panels. All text is inserted as text, never as HTML. |
| **Wrappers** (`ui/gl/wrapper.js`, `ui/luci/wrapper.js`) | Each draws the frame its admin panel expects (GL's cards, LuCI's sections), passes calls on, and maps the panel's theme colours onto the page. |
| **Adapters** (`rpc.lua` for GL, `rpcd.sh` for LuCI) | Pass the page's four calls (`get_status`, `get_devices`, `set_device`, `set_config`) on to the engine. They start it with a list of arguments, never a shell command line built from request data. |
| **Boot script** (`/etc/init.d/ts-devices`) | Applies the rules at boot, when the settings change and when the LAN or WAN comes up. It runs no background process. |
| **`deploy.sh`** | Run by the package on install: copies the page and adapter into place for each admin panel the router has, and removes them on uninstall. |

## Routing a packet

With an exit node set, Tailscale puts a default route in routing table 52 and
sends all traffic to it with an `ip rule` at priority 5270. The plugin
places its own rules just before that one:

```mermaid
flowchart TD
    P([Packet from a LAN device]) --> N["nft table inet ts_devices<br/>marks it by source MAC"]
    N -- "set to Direct" --> MD["mark: direct"]
    N -- "set to Tailscale,<br/>or no choice (default)" --> MT["mark: tailscale"]

    MD --> R1{"rule 5261:<br/>tailnet address?"}
    R1 -- yes --> TN["tailscale0 → tailnet peer<br/>(dropped if tailnet access is off)"]
    R1 -- no --> R2["rule 5262: the router's normal routing<br/>(GL: goto 6000 · OpenWrt: main table)"]
    R2 --> WAN([Regular internet])

    MT --> R3{"rule 5270 (Tailscale):<br/>exit node route?"}
    R3 -- yes --> EX([tailscale0 → exit node])
    R3 -- "no (exit node gone)" --> K{"rule 5280:<br/>kill switch on?"}
    K -- yes --> X([Blocked])
    K -- no --> WAN
```

| Priority | Owner | Rule |
|---|---|---|
| 5261 | plugin | Direct devices: `lookup 52 suppress_prefixlength 0` (tailnet addresses only, never the exit node) |
| 5262 | plugin | Direct devices: `goto 6000` on GL, `lookup main` on plain OpenWrt |
| 5263, 5264 | plugin | The same two rules for the router's own traffic (only with **Router traffic skips the exit node** on) |
| 5270 | Tailscale | `lookup 52`: everything else goes to the exit node |
| 5280 | plugin | Kill switch: Tailscale-marked packets that got past 5270 are `unreachable` |

The nftables table marks packets by source MAC address as they enter
from the LAN bridge (`br-lan`). Its forward chain drops Direct devices'
traffic to `tailscale0` when **Direct devices can reach the tailnet** is off.
When a device's choice changes, the engine resets that device's open
connections (`conntrack -D`), so the change takes effect at once.

## GL firmware and plain OpenWrt

Everything the engine reads from the router goes through four small
functions, with one set for each firmware. Everything else is shared.

| | GL.iNet firmware | Plain OpenWrt |
|---|---|---|
| Tailscale on, which exit node | GL's Tailscale settings (`uci tailscale`) | `tailscale status` (only while Tailscale runs) |
| Device names | GL's Clients page, then DHCP reservations | DHCP reservations |
| Device list | GL's client list (`ubus call gl-clients list`) | Neighbour table (online) and DHCP leases |
| Firewall check | Not needed: GL sets up the firewall for Tailscale | A `tailscale0` zone with masquerading and a forwarding from `lan` |
| Direct devices continue at | GL's policy rule 6000 | The main routing table |
| Kill switch | Active once an exit node is chosen | Active whenever it is turned on |

The engine checks for `/etc/glversion` to tell the two apart.

## Isolation

The plugin owns only:

- the settings file `/etc/config/ts_devices`
- the nftables table `inet ts_devices`
- the IPv4 rules at priorities 5261–5264 and 5280
- runtime files in `/var/run/ts-devices`
- its own files under `/usr/bin`, `/usr/share/ts-devices` and `/etc/init.d`,
  plus each admin panel's page and adapter.

It never changes the router's network or firewall settings, GL's VPN or
Tailscale settings, or Tailscale's own preferences: it never runs
`tailscale up` or `tailscale set`. Turning it off (`enabled 0`) or
uninstalling it removes its rules and table, and the router routes exactly
as it did before.

## Installing

1. The one-line installer (`pkg/install.sh`) runs the shared compatibility
   check (`pkg/check.sh`). It then downloads the package from the same GitHub
   release, checks its SHA-256 and installs it with `opkg` (`.ipk`) or `apk`
   (`.apk`).
2. The package's scripts run the same check again, enable the boot script
   and run `deploy.sh`.
3. `deploy.sh` copies the GL page and adapter if GL's admin panel is
   present, and the LuCI ones if LuCI is present. It then tells each panel
   to reload.

Uninstalling runs these steps in reverse.
