# Install, upgrade and uninstall

[← Back to the README](../README.md)

## Requirements

| | GL.iNet | Plain OpenWrt (experimental) |
|---|---|---|
| Firmware | GL firmware **4.x** in **Router** mode | OpenWrt **23.05** or newer (opkg), or **25.12** and newer (apk) |
| Firewall | **fw4 / nftables** (OpenWrt 22.03 or newer). Check with `ls /sbin/fw4`. iptables-based firmware isn't supported. | same |
| Tailscale | Set up on GL's **Applications → Tailscale** page, with an **exit node** chosen | The `tailscale` package, logged in, with an exit node chosen ([setup below](#plain-openwrt-one-time-setup)) |
| Other | | The `ip-full` package and a firewall zone for Tailscale ([setup below](#plain-openwrt-one-time-setup)) |
| Access | SSH as `root` (same password as GL's admin panel) | SSH as `root` |

**Tested on:**
- GL-AXT1800 (Slate AX), firmware 4.8.5 (OpenWrt 23.05), Tailscale 1.80.3.
- Plain OpenWrt 24.10 and 25.12, only in Docker with a stand-in exit node
  (see [development](development.md#testing)).

Other models and firmware should work if they meet the requirements, but
haven't been tried. Reports are welcome.

## Install

SSH into the router (for example `ssh root@192.168.8.1`) and run:

```sh
curl -fsSL -o /tmp/tsd-install.sh https://github.com/karthik-ir/gl-tailscale-devices/releases/latest/download/install.sh && sh /tmp/tsd-install.sh
```

No `curl` on your router? Use `wget -O /tmp/tsd-install.sh` with the same
URL.

The installer:
1. Checks that the router is supported. If it isn't, it says why and changes nothing.
2. Downloads the package from the latest
   [release](https://github.com/karthik-ir/gl-tailscale-devices/releases)
   and checks its SHA-256.
3. Installs it with `opkg`, or with `apk` on OpenWrt 25.12 and newer.

Then open the page:

- **GL admin panel:** Applications → Tailscale Devices
- **LuCI:** Services → Tailscale Devices. On GL routers, LuCI is on port
  8080 if it's installed.

### Other ways to install

- **A specific version:** `TSD_VERSION=v0.1.0 sh /tmp/tsd-install.sh`
- **Without the installer:**
  1. Download the package from a release: `ts-devices.ipk`, or
     `ts-devices.apk` for OpenWrt 25.12 and newer.
  2. Copy it to the router's `/tmp`.
  3. Run `opkg install /tmp/ts-devices.ipk`, or
     `apk add --allow-untrusted /tmp/ts-devices.apk`.

  The package isn't signed by OpenWrt, so check it against its `.sha256`
  file first. The package runs the same compatibility check as the
  installer.

## Plain OpenWrt: one-time setup

The plugin never changes your network, firewall or Tailscale settings, so on
stock OpenWrt these steps are yours to do before installing it:

1. Install Tailscale and the full `ip` command, then log in and choose an
   exit node:

   ```sh
   opkg update && opkg install tailscale ip-full     # 25.12+: apk update && apk add tailscale ip-full
   tailscale up
   tailscale set --exit-node=<exit node name or IP>
   ```

2. Let LAN traffic out through Tailscale. This needs three things:
   - an interface on `tailscale0`
   - a firewall zone for it, with masquerading
   - a forwarding from `lan` to that zone

   Set them up in LuCI (Network → Interfaces, Network → Firewall), or on the
   command line:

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

   If this is missing, the plugin's page tells you.

3. Run the installer.

How plain OpenWrt differs from GL is listed in
[Settings and command line](usage.md#plain-openwrt).

## Upgrade

Run the install command again. Your settings are kept.

After a **firmware upgrade**, run the installer again. Your settings survive
the upgrade (`/lib/upgrade/keep.d/ts-devices`), but the package may not.

## Uninstall

On the router:

```sh
opkg remove ts-devices      # OpenWrt 25.12 and newer: apk del ts-devices
```

`ts-devices uninstall` does the same. Uninstalling removes:
- the plugin's routing rules and nftables table
- its web pages
- its files and its boot script

The router then routes exactly as before. Like any OpenWrt package, it keeps
your settings in `/etc/config/ts_devices` if you changed them. Delete that
file too for a complete removal.
