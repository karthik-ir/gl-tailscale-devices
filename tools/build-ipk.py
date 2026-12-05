#!/usr/bin/env python3
"""Build the ts-devices .ipk and the one-line installer into dist/.

    tools/build-ipk.py <version> [--repo owner/name]

Everything is shell, Lua and JavaScript, so one architecture-independent
("all") package works on every router model; no OpenWrt SDK is needed.
An .ipk is a gzipped tar holding debian-binary, control.tar.gz and
data.tar.gz. Output is reproducible: fixed owners, sorted entries, and
timestamps from SOURCE_DATE_EPOCH (or the last git commit).
"""
import argparse
import gzip
import hashlib
import io
import os
import re
import subprocess
import tarfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FILES = os.path.join(ROOT, "files")
PKG = os.path.join(ROOT, "pkg")
DIST = os.path.join(ROOT, "dist")

EXECUTABLE = {"usr/bin/ts-devices", "etc/init.d/ts-devices"}
CONFFILES = ["/etc/config/ts_devices"]


def mtime():
    if os.environ.get("SOURCE_DATE_EPOCH"):
        return int(os.environ["SOURCE_DATE_EPOCH"])
    try:
        out = subprocess.run(["git", "-C", ROOT, "log", "-1", "--format=%ct"],
                             capture_output=True, text=True, check=True)
        return int(out.stdout.strip())
    except (OSError, subprocess.CalledProcessError, ValueError):
        return 0


def targz(entries, when):
    """entries: [(name, bytes, mode)] -> gzipped tar bytes (no gzip timestamp)."""
    raw = io.BytesIO()
    with tarfile.open(fileobj=raw, mode="w", format=tarfile.GNU_FORMAT) as tar:
        for name, data, mode in entries:
            info = tarfile.TarInfo(name)
            info.size, info.mode, info.mtime = len(data), mode, when
            info.uid = info.gid = 0
            info.uname = info.gname = "root"
            tar.addfile(info, io.BytesIO(data))
    out = io.BytesIO()
    with gzip.GzipFile(fileobj=out, mode="wb", mtime=0, compresslevel=9) as gz:
        gz.write(raw.getvalue())
    return out.getvalue()


def read(path):
    with open(path, "rb") as f:
        return f.read()


def with_check(path):
    check = read(os.path.join(PKG, "check.sh")).decode().rstrip("\n")
    return read(path).decode().replace("@CHECK@", check)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("version")
    ap.add_argument("--repo", default=os.environ.get("GITHUB_REPOSITORY", "karthik-ir/gl-tailscale-devices"))
    args = ap.parse_args()
    version = args.version.lstrip("v")
    if not re.match(r"^[0-9][0-9A-Za-z.+~-]*$", version):
        raise SystemExit("bad version: " + args.version)
    when = mtime()

    data, size = [], 0
    for top, dirs, names in os.walk(FILES):
        dirs.sort()
        dirs[:] = [d for d in dirs if not d.startswith(".")]
        for n in sorted(names):
            if n.startswith("."):  # .DS_Store and similar never ship
                continue
            rel = os.path.relpath(os.path.join(top, n), FILES)
            body = read(os.path.join(top, n))
            data.append(("./" + rel, body, 0o755 if rel in EXECUTABLE else 0o644))
            size += len(body)

    control = "\n".join([
        "Package: ts-devices",
        "Version: " + version,
        "Source: https://github.com/" + args.repo,
        "License: MIT",
        "Section: net",
        "Architecture: all",
        "Installed-Size: %d" % size,
        "Maintainer: " + args.repo.split("/")[0],
        "Description: Per-device Tailscale exit node switch for GL.iNet routers.",
        " Adds Applications > Tailscale Devices to GL's admin panel.",
        "",
    ])
    ctrl = [
        ("./control", control.encode(), 0o644),
        ("./conffiles", ("\n".join(CONFFILES) + "\n").encode(), 0o644),
    ]
    for script in ("preinst", "postinst", "prerm", "postrm"):
        ctrl.append(("./" + script, with_check(os.path.join(PKG, script)).encode(), 0o755))

    ipk = targz([
        ("./debian-binary", b"2.0\n", 0o644),
        ("./data.tar.gz", targz(data, when), 0o644),
        ("./control.tar.gz", targz(ctrl, when), 0o644),
    ], when)

    os.makedirs(DIST, exist_ok=True)
    outputs = {
        "ts-devices.ipk": ipk,
        # the installer downloads the package of its own release (tag v<version>)
        "install.sh": with_check(os.path.join(PKG, "install.sh"))
        .replace("@REPO@", args.repo).replace("@TAG@", "v" + version).encode(),
    }
    for name, body in outputs.items():
        with open(os.path.join(DIST, name), "wb") as f:
            f.write(body)
        with open(os.path.join(DIST, name + ".sha256"), "w") as f:
            f.write("%s  %s\n" % (hashlib.sha256(body).hexdigest(), name))
        print("built dist/%s (%d bytes)" % (name, len(body)))
    os.chmod(os.path.join(DIST, "install.sh"), 0o755)
    print("version", version, "files", len(data))


if __name__ == "__main__":
    main()
