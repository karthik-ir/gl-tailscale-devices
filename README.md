# Tailscale Devices for GL.iNet and OpenWrt routers

Choose, device by device, which clients on your router go out through your
**Tailscale exit node** and which use the **regular internet**, much like
GL's VPN dashboard does for WireGuard and OpenVPN.

On GL.iNet routers it adds a page to GL's admin panel under **Applications →
Tailscale Devices**. Where the router has LuCI (plain OpenWrt, or GL's LuCI on
port 8080) the same page is under **Services → Tailscale Devices**: one switch
per device, plus a few global settings. Plain OpenWrt support is
[experimental](#plain-openwrt-experimental).

![Tailscale Devices page in GL's admin panel](docs/screenshot.png)

<sub>Device names and addresses in the screenshot are examples.</sub>

> Unofficial community project. Not affiliated with or endorsed by GL.iNet or
> Tailscale.

## Features

- **Per-device switch:** Tailscale or Direct, applied instantly. Open
  connections of a device are reset, so the change takes effect right away.
- **Default policy** for devices you haven't chosen for (new devices included).
- **Device names from the router:** uses the names you gave devices on GL's
  Clients page or in DHCP reservations, then the name the device announces.
- **Tailnet access for direct devices:** optionally keep reaching tailnet peers
  and subnet routes while browsing directly.
- **Router direct** (optional): the router's own traffic skips the exit node.
- **Kill switch** (optional): Tailscale devices get no internet, instead of
  leaking to the WAN, when the exit node route is gone.
- **Health checks** shown on the page and with `ts-devices status`.
- **Isolated by design:** only reads the router's, GL's and Tailscale's
  settings, never writes them. Uninstalling removes everything it added except
  your settings file.

## Requirements

| | GL.iNet | Plain OpenWrt (experimental) |
|---|---|---|
| Firmware | GL firmware **4.x** in **Router** mode | OpenWrt **23.05** or newer (opkg), or **25.12** and newer (apk) |
| Firewall | **fw4 / nftables** (OpenWrt 22.03 or newer). Check with `ls /sbin/fw4`. iptables-based firmware is not supported. | same |
| Tailscale | Set up and working on GL's **Applications → Tailscale** page, with an **exit node** selected | The `tailscale` package, logged in, with an exit node chosen (see [below](#plain-openwrt-experimental)) |
| Other | | The `ip-full` package, and a firewall zone for Tailscale |
| Access | SSH as `root` to run the installer (same password as GL's admin panel) | SSH as `root` |

**Tested on:** GL-AXT1800 (Slate AX), firmware 4.8.5 (OpenWrt 23.05),
Tailscale 1.80.3. Plain OpenWrt 24.10 and 25.12 are tested only in Docker
(`tools/openwrt-docker.sh`), with a stand-in for the exit node. Other models
and firmware should work if they meet the requirements above, but are
untested. Reports are welcome.

## Install

SSH into the router (`ssh root@192.168.8.1`) and run:

```sh
curl -fsSL -o /tmp/tsd-install.sh https://github.com/karthik-ir/gl-tailscale-devices/releases/latest/download/install.sh && sh /tmp/tsd-install.sh
```

(No `curl` on your router? Use `wget -O /tmp/tsd-install.sh` with the same
URL instead.)

The installer checks that your router is supported, downloads the package
from the latest [release](https://github.com/karthik-ir/gl-tailscale-devices/releases),
verifies its SHA-256 checksum and installs it with `opkg` (or with `apk` on
OpenWrt 25.12 and newer). If the router isn't supported, it says why and
changes nothing.

Then open GL's admin panel and go to **Applications → Tailscale Devices**.
If the router also runs LuCI (GL serves it on port 8080, sign in as `root`
with the admin password), the same page is under **Services → Tailscale
Devices**. The installer adds the page to each of the two that it finds.

- **Upgrade:** run the same command again. Your settings are kept.
- **Specific version:** `TSD_VERSION=v0.1.0 sh /tmp/tsd-install.sh`
- **Without the installer:** download `ts-devices.ipk` from a release, copy
  it to the router and run `opkg install /tmp/ts-devices.ipk`. On OpenWrt
  25.12 and newer use `ts-devices.apk` and `apk add --allow-untrusted
  /tmp/ts-devices.apk` (the package isn't signed by OpenWrt; check it against
  its `.sha256` file). The package runs the same compatibility check.

### Plain OpenWrt (experimental)

The plugin works the same way on stock OpenWrt, with a few differences. It
still never changes your network, firewall or Tailscale settings, so a few
one-time steps are yours to do:

1. Install Tailscale and the full `ip` command, then log in and choose an exit
   node:

   ```sh
   opkg update && opkg install tailscale ip-full     # 25.12+: apk update && apk add tailscale ip-full
   tailscale up
   tailscale set --exit-node=<exit node name or IP>
   ```

2. Let LAN traffic out through Tailscale: an interface on `tailscale0`, a
   firewall zone for it with masquerading, and a forwarding from `lan`. In
   LuCI (Network → Interfaces, Network → Firewall) or on the command line:

   ```sh
   uci set network.tailscale=interface
   uci set network.tailscale.proto=none
   uci set network.tailscale.device=tailscale0
   uci add firewall zone
   uci set firewall.@zone[-1].name=tailscale
   uci add_list firewall.@zone[-1].network=tailscale
   uci set firewall.@zone[-1].input=REJECT
   uci set firewall.@zone[-1].output=ACCEPT
   uci set firewall.@zone[-1].forward=REJECT
   uci set firewall.@zone[-1].masq=1
   uci set firewall.@zone[-1].mtu_fix=1
   uci add firewall forwarding
   uci set firewall.@forwarding[-1].src=lan
   uci set firewall.@forwarding[-1].dest=tailscale
   uci commit network && uci commit firewall
   /etc/init.d/network reload && /etc/init.d/firewall reload
   ```

   The plugin checks for this and says so on its page if it's missing.

3. Run the installer above.

Differences from GL:

- **Exit node:** read from Tailscale itself (`tailscale status`), so the page
  knows it only while Tailscale is running.
- **Devices:** those the router sees on the LAN now (online), plus every DHCP
  lease, named from DHCP reservations or the name the device announced.
  "Online" means seen in roughly the last minute.
- **Kill switch:** on whenever you turn it on, even before Tailscale is up
  (at boot, when it matters most). With no exit node chosen, devices set to
  Tailscale then have no internet; the page warns about this.
- **Direct devices** use the main routing table (GL has its own policy rules
  for this).

> After a firmware upgrade, run the installer again. Your settings are kept
> (`/lib/upgrade/keep.d/ts-devices`), but the package itself may not be.

## Usage

### Web page

- Flip a device's switch between **Tailscale** and **Direct**.
- **Reset** returns a device to the default policy.
- Settings at the top: default policy, tailnet access, router direct, kill
  switch, and turning the plugin off.

### Command line (on the router)

```sh
ts-devices status                              # settings, health checks, devices
ts-devices status --json                       # the same, as JSON
ts-devices devices --json                      # known devices and their policy, as JSON
ts-devices set AA:BB:CC:DD:EE:FF direct Laptop # or: tailscale | default
ts-devices option default_policy direct        # change settings
ts-devices option killswitch 1 router_direct 0
ts-devices clear                               # remove rules (until next apply)
ts-devices apply
```

### Settings (`/etc/config/ts_devices`)

| Option | Default | Meaning |
|---|---|---|
| `enabled` | `1` | `0` removes all of the plugin's rules; the router behaves as stock |
| `default_policy` | `tailscale` | Policy for devices without their own choice |
| `tailnet_access` | `1` | Direct devices may still reach tailnet peers and subnet routes |
| `router_direct` | `0` | The router's own traffic, including DNS upstreams, skips the exit node |
| `killswitch` | `0` | Block Tailscale devices when the exit node route is gone |
| `lan_dev` | `br-lan` | LAN bridge to act on |

## How it works

When an exit node is set, Tailscale puts a default route in routing table 52
and sends all traffic there with an `ip rule` at priority 5270. The plugin adds
its own pieces in front of that:

- An nftables table **`inet ts_devices`** marks packets arriving from the LAN
  by source MAC: one mark for direct devices, another for Tailscale devices.
- **`ip rule`s 5261–5262** send direct-marked packets on to the router's
  normal routing (GL's policy rules, or the main table on plain OpenWrt),
  after first letting them reach tailnet addresses (table 52 without its
  default route). With tailnet access off, the nftables table drops that
  tailnet traffic instead, so it never leaks to the WAN.
- Optional rules **5263–5264** (router direct) and **5280** (kill switch).

Everything is done by one script, `/usr/bin/ts-devices`: it applies the rules,
runs the health checks and lists the devices (`status --json`, `devices --json`),
so the logic exists once. The web page is one piece of plain JavaScript shared
by both admin UIs; each UI has a thin adapter that passes its calls to the
script:

```
GL admin panel ─ GL wrapper ─┐                                     ┌─ ip rules, nft table
                             ├─ shared page ─ adapter ─ ts-devices ┤
LuCI ─────────── LuCI wrapper┘                                     └─ router / GL / Tailscale (read only)
```

The script reads the router's own settings through a few small functions
(Tailscale's state, device names, the device list, the firewall check), one
set for GL firmware and one for plain OpenWrt; everything else is shared.

The adapters (a Lua module for GL, an rpcd script for LuCI) never build shell
commands from request data; the script validates every value itself.

### What it never touches

The router's network and firewall settings; GL's VPN policy and Tailscale
settings; Tailscale's own preferences (it never runs `tailscale up` or
`tailscale set`); your exit node.

## Uninstall

On the router:

```sh
opkg remove ts-devices      # OpenWrt 25.12 and newer: apk del ts-devices
```

(`ts-devices uninstall` does the same.) This removes the plugin's rules, its
nftables table, its files and its boot script. Like any OpenWrt package, it
keeps your settings in `/etc/config/ts_devices` if you changed them; delete
that file too for a complete removal.

## Project layout

| Path | What it is |
|---|---|
| `files/` | Files installed on the router, at their target paths |
| `files/usr/bin/ts-devices` | The engine: rules, health checks, JSON output |
| `files/usr/share/ts-devices/ui/` | The web pages and adapters of each admin UI. `deploy.sh` copies the ones for the admin UIs the router has into place |
| `ui/core/core.js` | The page itself: plain JavaScript, no framework, shared by every host |
| `ui/gl/wrapper.js` | GL's wrapper: GL's title and cards, GL's RPC call and theme colours |
| `ui/luci/wrapper.js` | LuCI's wrapper: a LuCI view, rpcd calls, LuCI's theme colours |
| `ui/dev/harness.html` | Try the page with fake data in a browser, no router needed |
| `pkg/` | Package scripts, the shared compatibility check and the one-line installer |
| `tools/build-ipk.py` | Build `dist/ts-devices.ipk` and `dist/install.sh` (needs Python 3) |
| `tools/build-apk.sh` | Build `dist/ts-devices.apk` for OpenWrt 25.12+ (needs Docker: uses Alpine's `apk mkpkg`) |
| `.github/workflows/release.yml` | CI: checks and builds on every push; a `v*` tag publishes a release |
| `tools/install.sh` | Developer install over SSH from a checkout. Not a package: don't use it on a router that has the package installed. |
| `tools/build-ui.sh` | Build and check each admin UI's page into `files/usr/share/ts-devices/ui/` (needs Node.js) |
| `tools/snapshot.sh` | Record router state, to diff before and after install |
| `tools/rpc.sh` | Call the plugin's RPC methods from the router, for testing |
| `tools/test-engine.sh` | Test the installed engine's JSON and exit-node states over SSH (read-only; needs `jq`) |
| `tools/openwrt-docker.sh` | Run stock OpenWrt (24.10 or 25.12) and a LAN client in Docker, install this checkout with the installer and test it: engine, firewall check, real routing, kill switch, device list. No router needed (needs Docker and `jq`) |

After editing anything in `ui/`, run `tools/build-ui.sh` and commit both the
sources and the built pages (CI checks they match). To try the page without a
router: `python3 -m http.server` in the repo root, then open
`/ui/dev/harness.html`.

To release: push a tag such as `v0.2.0`. GitHub Actions builds both packages
and the installer and publishes them, with checksums, as a GitHub release.

## Known limitations

- IPv4 only for the per-device choice.
- Only tested on one GL model and firmware, and on plain OpenWrt only in
  Docker without a real tailnet (see Requirements).
- The kill switch has not been tested during a real exit-node outage.
- Relies on GL's undocumented web UI internals, which a firmware update could
  change.
- Plain OpenWrt: only the LAN bridge (`lan_dev`, default `br-lan`) is
  handled; no support for mwan3 or pbr policy routing.

## License

[MIT](LICENSE)
