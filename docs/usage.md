# Settings and command line

[← Back to the README](../README.md)

## The page

**Settings** (top card):

| Setting | What it does |
|---|---|
| **Per-device control** | Turns the plugin on or off. When off, its rules are removed and every device follows Tailscale's normal routing. |
| **Devices without a choice use** | The default for devices you haven't set: Tailscale or Direct. New devices get it too. |
| **Direct devices can reach the tailnet** | Direct devices browse through the regular internet but can still reach your other Tailscale devices and subnet routes. |
| **Router traffic skips the exit node** | The router's own traffic, including the DNS lookups every device relies on, uses the regular internet. |
| **Kill switch** | If the exit node's route goes away, devices set to Tailscale are blocked instead of falling back to the regular internet. |

The coloured box under the description shows the health checks:
- Green means the exit node is online and every routing check passed.
- Orange lists whatever needs attention.

**Devices** (bottom card): one switch per device, Tailscale or Direct.
- Changes apply at once, and the device's open connections are reset so
  they reconnect the new way.
- **Reset** returns a device to the default.
- **Search** finds a device by name, MAC or IP.

Badges next to a device:

| Badge | Meaning |
|---|---|
| **Offline** | Not seen on the network recently. Its choice still applies when it comes back. |
| **Private address** | The device uses a randomised Wi-Fi MAC. If it picks a new one, the router sees a new device, which gets the default. Turn off the private address for this network on the device to keep its choice. |
| **Not on LAN** | The device is on another network, such as the guest Wi-Fi. Only the main LAN is controlled. |

Device names come from the names you gave devices on the router. On GL,
that's the Clients page; on any router, DHCP reservations. If neither has
one, the name the device announces is used.

## Command line

On the router:

```sh
ts-devices status                              # settings, health checks, devices
ts-devices status --json                       # the same, as JSON
ts-devices devices --json                      # known devices and their policy, as JSON
ts-devices set AA:BB:CC:DD:EE:FF direct Laptop # or: tailscale | default
ts-devices option default_policy direct        # change settings
ts-devices option killswitch 1 router_direct 0
ts-devices clear                               # remove the rules (until the next apply)
ts-devices apply
```

## Settings file

`/etc/config/ts_devices`:

| Option | Default | Meaning |
|---|---|---|
| `enabled` | `1` | `0` removes all of the plugin's rules; the router behaves as stock |
| `default_policy` | `tailscale` | Policy for devices without their own choice |
| `tailnet_access` | `1` | Direct devices may still reach tailnet peers and subnet routes |
| `router_direct` | `0` | The router's own traffic, including DNS upstreams, skips the exit node |
| `killswitch` | `0` | Block Tailscale devices when the exit node route is gone |
| `lan_dev` | `br-lan` | The LAN bridge to act on |

Each device you set has its own `device` section with its `mac`, `policy`
and an optional `name`.

## Plain OpenWrt

Plain OpenWrt works the same way, with these differences:

- **Exit node:** read from Tailscale itself (`tailscale status`), so the page
  can only show it while Tailscale is running.
- **Devices:**
  - The list shows the devices the router sees on the LAN now, plus every
    DHCP lease.
  - Names come from DHCP reservations or the name the device announced.
  - "Online" means seen in roughly the last minute.
- **Kill switch:** on whenever you turn it on, even before Tailscale is up,
  which matters most at boot. If no exit node is chosen, devices set to
  Tailscale then have no internet. The page warns about this.
- **Direct devices** use the main routing table. GL has its own policy rules
  for this.
- **Firewall:** the page warns if LAN traffic can't leave through Tailscale
  (see the [one-time setup](install.md#plain-openwrt-one-time-setup)).

## Limitations

- The per-device choice is IPv4 only.
- **Tested on:**
  - one GL model and firmware
  - plain OpenWrt, only in Docker, without a real tailnet
- The kill switch hasn't been tested during a real exit-node outage.
- The GL page relies on GL's undocumented web UI internals, which a firmware
  update could change.
- Only the LAN bridge (`lan_dev`, default `br-lan`) is handled; there's no
  support for mwan3 or pbr policy routing.
