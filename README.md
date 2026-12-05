# Tailscale Devices for GL.iNet routers

Choose, device by device, which clients on your GL.iNet router go out through
your **Tailscale exit node** and which use the **regular internet**, much like
GL's VPN dashboard does for WireGuard and OpenVPN.

It adds a page to GL's admin panel under **Applications → Tailscale Devices**:
one switch per device, plus a few global settings.

> Unofficial community project. Not affiliated with or endorsed by GL.iNet or
> Tailscale.

## Features

- **Per-device switch:** Tailscale or Direct, applied instantly. Open
  connections of a device are reset, so the change takes effect right away.
- **Default policy** for devices you haven't chosen for (new devices included).
- **Device names from GL:** uses the names you gave devices on GL's Clients
  page or in DHCP reservations, then the name the device announces.
- **Tailnet access for direct devices:** optionally keep reaching tailnet peers
  and subnet routes while browsing directly.
- **Router direct** (optional): the router's own traffic skips the exit node.
- **Kill switch** (optional): Tailscale devices get no internet, instead of
  leaking to the WAN, when the exit node route is gone.
- **Health checks** shown on the page and with `ts-devices status`.
- **Isolated by design:** only reads GL and Tailscale settings, never writes
  them. A clean uninstall removes everything it added.

## Requirements

| | |
|---|---|
| Router | GL.iNet with firmware **4.x** in **Router** mode |
| Firewall | **fw4 / nftables** (OpenWrt 22.03 or newer). Check with `ls /sbin/fw4`. iptables-based firmware is not supported. |
| Tailscale | Set up and working on GL's **Applications → Tailscale** page, with an **exit node** selected |
| Access | SSH as `root`, with key login, for the install script |

**Tested on:** GL-AXT1800 (Slate AX), firmware 4.8.5 (OpenWrt 23.05),
Tailscale 1.80.3. Other models and firmware should work if they meet the
requirements above, but are untested. Reports are welcome.

## Install

From a Mac or Linux machine, with SSH key access to the router:

```bash
git clone https://github.com/karthik-ir/gl-tailscale-devices.git
cd gl-tailscale-devices
tools/install.sh root@192.168.8.1
```

The script copies the plugin files, enables the service and prints
`ts-devices status`. Running it again upgrades in place; your device choices
in `/etc/config/ts_devices` are never overwritten.

Then open GL's admin panel and go to **Applications → Tailscale Devices**.

> After a firmware upgrade, run the install script again. Your settings are
> kept (`/lib/upgrade/keep.d/ts-devices`), but the plugin files are not.

## Usage

### Web page

- Flip a device's switch between **Tailscale** and **Direct**.
- **Reset** returns a device to the default policy.
- Settings at the top: default policy, tailnet access, router direct, kill
  switch, and turning the plugin off.

### Command line (on the router)

```sh
ts-devices status                              # settings, health checks, devices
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
- **`ip rule`s 5261–5262** send direct-marked packets to the main routing
  table, after first letting them reach tailnet addresses (table 52 without
  its default route). With tailnet access off, the nftables table drops that
  tailnet traffic instead, so it never leaks to the WAN.
- Optional rules **5263–5264** (router direct) and **5280** (kill switch).

Everything is applied by one script, `/usr/bin/ts-devices`. The web page talks
to a small Lua RPC module that only reads state and calls that script.

### What it never touches

GL's network, firewall, VPN policy and Tailscale settings; Tailscale's own
preferences (it never runs `tailscale up` or `tailscale set`); your exit node.

## Uninstall

On the router:

```sh
ts-devices uninstall
```

This removes the plugin's rules, its nftables table, its files and its boot
script. Your `/etc/config/ts_devices` is removed too.

## Project layout

| Path | What it is |
|---|---|
| `files/` | Files installed on the router, at their target paths |
| `ui/tsdevices.view.js` | Source of the web page (Vue 2 render function, GL's view format) |
| `tools/install.sh` | Install or upgrade over SSH |
| `tools/build-ui.sh` | Check and gzip the page into `files/www/views/` (needs Node.js) |
| `tools/snapshot.sh` | Record router state, to diff before and after install |
| `tools/rpc.sh` | Call the plugin's RPC methods from the router, for testing |

After editing `ui/tsdevices.view.js`, run `tools/build-ui.sh` and commit both
the source and the built `.gz`.

## Known limitations

- IPv4 only for the per-device choice.
- Not packaged as an `.ipk` yet; install with the script.
- Only tested on one model and firmware (see Requirements).
- The kill switch has not been tested during a real exit-node outage.
- Relies on GL's undocumented web UI internals, which a firmware update could
  change.

## License

[MIT](LICENSE)
