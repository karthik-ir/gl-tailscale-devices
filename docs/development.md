# Development

[← Back to the README](../README.md) · [How it works](architecture.md)

## Project layout

| Path | What it is |
|---|---|
| `files/` | Files installed on the router, at their target paths |
| `files/usr/bin/ts-devices` | The engine: rules, health checks, JSON output |
| `files/usr/share/ts-devices/ui/` | Each admin panel's built page and adapter. `deploy.sh` copies the ones for the panels the router has into place |
| `ui/core/core.js` | The page itself: plain JavaScript, no framework, shared by both admin panels |
| `ui/gl/wrapper.js` | GL's wrapper: GL's title and cards, GL's RPC call and theme colours |
| `ui/luci/wrapper.js` | LuCI's wrapper: a LuCI view, rpcd calls, LuCI's theme colours |
| `ui/dev/harness.html` | Try the page with fake data in a browser, no router needed |
| `pkg/` | Package scripts, the shared compatibility check and the one-line installer |
| `tools/build-ui.sh` | Build each admin panel's page into `files/usr/share/ts-devices/ui/`, or check it's current (needs Node.js) |
| `tools/build-ipk.py` | Build `dist/ts-devices.ipk` and `dist/install.sh` (needs Python 3) |
| `tools/build-apk.sh` | Build `dist/ts-devices.apk` for OpenWrt 25.12+ (needs Docker: uses Alpine's `apk mkpkg`) |
| `tools/install.sh` | Developer install over SSH from a checkout. Not a package: don't use it on a router that has the package installed |
| `tools/test-engine.sh` | Test the installed engine's JSON output and exit-node states (read-only; needs `jq`) |
| `tools/openwrt-docker.sh` | Stock OpenWrt and a LAN client in Docker, for end-to-end tests |
| `tools/snapshot.sh` | Record the router's state, to compare before and after an install |
| `tools/rpc.sh` | Call the plugin's RPC methods on the router, for testing |
| `tools/release-version.sh` | Decides in CI whether a run publishes a release, and its version |
| `.github/workflows/release.yml` | CI: checks and builds on every push; publishes releases (see [Releasing](#releasing)) |

## Changing the page

1. Edit the files in `ui/`.
2. Run `tools/build-ui.sh`.
3. Commit both the sources and the built pages. CI checks that they match.

To try the page without a router, run `python3 -m http.server` in the repo
root, then open `http://localhost:8000/ui/dev/harness.html`. The harness takes
a few query options:
- `?host=openwrt`: show the page as on plain OpenWrt.
- `?noexit=1`: no exit node chosen.

## Testing

- **On a router:** `tools/test-engine.sh [root@router]` checks the installed
  engine over SSH. It covers the JSON output, the LuCI adapter, and every
  exit-node state, using a fake `tailscale` command. It changes no
  configuration.
- **Without a router:** `tools/openwrt-docker.sh` runs stock OpenWrt (24.10 or
  25.12) and a LAN client in Docker (needs Docker and `jq`).

  ```sh
  tools/openwrt-docker.sh up 24.10.8   # or 25.12.6
  tools/openwrt-docker.sh install      # build this checkout and install it with the real installer
  tools/openwrt-docker.sh test         # engine, firewall check, real routing, kill switch, device list
  tools/openwrt-docker.sh down
  ```

  A container can't join a tailnet. Instead, a dummy `tailscale0` with
  Tailscale's own table 52 and rule 5270 stands in for the exit node.
  LuCI is at `http://127.0.0.1:8081`: sign in as `root`, no password.
- **Isolation:** run `tools/snapshot.sh` before and after installing on a
  router. Only the plugin's own files, table and rules should differ.

## Releasing

Releases are automatic. When a pull request is merged into `main`, CI
publishes a new GitHub release containing:
- the `.ipk` and the `.apk`
- the one-line installer
- their checksums

It only releases if something that goes into the package changed since the
last release: `files/`, `pkg/` or the package build scripts. A docs-only or
CI-only merge publishes nothing.

The version is the last release's, one step up. Choose the step with a
label on the pull request before you merge it:

| Label | Example step |
|---|---|
| none | `v0.2.0` → `v0.2.1` |
| `release:minor` | `v0.2.1` → `v0.3.0` |
| `release:major` | `v0.3.0` → `v1.0.0` |
| `release:skip` | no release |

To release a specific version by hand, push a tag such as `v1.2.3`. Every
other push to `main` without a package change, and every pull request,
only builds and checks.
