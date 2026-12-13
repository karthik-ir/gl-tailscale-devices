# Tailscale Devices

**Choose which devices on your router use your Tailscale exit node and
which use the regular internet: one switch per device.**

For GL.iNet routers, and (experimentally) for any OpenWrt router with
Tailscale.

![Tailscale Devices page in GL's admin panel](docs/screenshot.png)

<sub>Device names and addresses in the screenshots are examples.</sub>

## Why

When you choose an exit node for Tailscale on your router, **every** device
on the network goes through it. There's no way to say "only the laptop".

Tailscale Devices adds that choice. Every device keeps using the router as
usual; the router decides per device where its traffic goes. Nothing is
installed on the devices themselves, so it also works for TVs, consoles,
smart speakers and anything else that can't run Tailscale.

## Who it's for

- **Travellers with a travel router.** Send your laptop and phone home
  through your own exit node, for your bank, your streaming services and
  your home network. The rest of the group keeps the fast local
  connection.
- **Remote workers.** Route the work laptop through the office exit node,
  while the TV and the game console stay direct and don't lag.
- **Households with an exit node elsewhere.** Put the smart TV or a
  streaming stick behind it without touching the device, and leave
  everything else alone.
- **Anyone who needs to be sure.** With the kill switch on, devices set to
  Tailscale are cut off rather than leaking onto the local internet if the
  exit node drops.

## How to use it

1. **Set up Tailscale with an exit node on your router.** On GL routers this
   is **Applications → Tailscale**; for plain OpenWrt, see the
   [one-time setup](docs/install.md#plain-openwrt-one-time-setup).
2. **Install the plugin.** SSH into the router and run:

   ```sh
   curl -fsSL -o /tmp/tsd-install.sh https://github.com/karthik-ir/gl-tailscale-devices/releases/latest/download/install.sh && sh /tmp/tsd-install.sh
   ```

3. **Open the page.**
   - GL admin panel: **Applications → Tailscale Devices**
   - LuCI: **Services → Tailscale Devices**
4. **Flip a device's switch:** **Tailscale** or **Direct**. It takes effect
   at once. Devices you haven't set follow the default, which you choose at
   the top of the page.

![The same page in LuCI on plain OpenWrt](docs/screenshot-luci.png)

## What you get

- **A switch per device**, applied instantly, with a default for new devices.
- **Device names you already gave them** on the router, such as GL's Clients
  page or DHCP reservations.
- **Optional extras:**
  - Direct devices can still reach your tailnet.
  - The router's own traffic can skip the exit node.
  - A kill switch for Tailscale devices.
- **Health checks** on the page: it tells you when the exit node is offline,
  or when something stops the routing from working.
- **Safe to try:** it never changes your router's, GL's or Tailscale's
  settings, only adds its own rules. Turn it off or uninstall it, and the
  router routes exactly as before.

## Supported routers

| Router | Status |
|---|---|
| GL.iNet, firmware 4.x (fw4/nftables), Router mode | Supported. Tested on GL-AXT1800 (Slate AX), firmware 4.8.5 |
| OpenWrt 23.05 or newer, with Tailscale (opkg or apk) | Experimental. Tested on 24.10 and 25.12 in Docker |

The full requirements are in the [install guide](docs/install.md#requirements).

## Documentation

- [Install, upgrade and uninstall](docs/install.md)
- [Settings and command line](docs/usage.md): every option, the
  `ts-devices` command, plain OpenWrt differences and limitations
- [How it works](docs/architecture.md): architecture and routing diagrams,
  and what the plugin owns and never touches
- [Development](docs/development.md): project layout, building, testing and
  releasing

> Unofficial community project. Not affiliated with or endorsed by GL.iNet
> or Tailscale.

## License

[MIT](LICENSE)
