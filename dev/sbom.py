#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 missing-foss
#
# SPDX-License-Identifier: GPL-3.0-or-later
"""Write a release's SBOMs: <asset>.cdx.json for each asset, CycloneDX 1.7.

    python3 dev/sbom.py OUT_DIR VERSION ASSET [ASSET ...] [--trivy PATH]

Every asset is built from the same commit and pubspec.lock, so each gets the
same SBOM under its own name (releases.md, The SBOM). What it lists:

- every package in pubspec.lock, from Trivy, with the sha256 the lockfile
  records for a hosted package added, since Trivy drops it. Dev packages are
  included: the lockfile does not record which packages only the dev tools
  pull in;
- the packages that come with the Flutter SDK (`source: sdk`), which the
  lockfile and Trivy both give as 0.0.0, at the Flutter version pinned in
  .tool-versions: the build uses that SDK, and its engine
  (libflutter_linux_gtk.so in the Linux archive) is the `flutter` package's.

It fails closed, writing nothing, when Trivy fails, when Trivy's packages are
not exactly the lockfile's, when a package is listed twice or a component
nests others, when the SDK packages Trivy gives as 0.0.0 are not exactly the
lockfile's `source: sdk` ones, when .tool-versions pins no Flutter, when a
hosted package has no sha256 in the lockfile, or when any package is left
without a version.
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LOCK = ROOT / "pubspec.lock"
TOOL_VERSIONS = ROOT / ".tool-versions"
APP = "trobar-desktop"
SPEC = "1.7"

_ENTRY = re.compile(r"^  ([a-z0-9_]+):\n((?:    .*\n)+)", re.MULTILINE)


class SbomError(Exception):
    """The SBOM can't be trusted, so none is written."""


def locked(text: str) -> dict[str, dict[str, str | None]]:
    """name -> {version, source, sha256} for each package in pubspec.lock."""
    start = text.find("\npackages:\n")
    end = text.find("\nsdks:\n")
    if start < 0 or end < 0:
        raise SbomError("pubspec.lock has no packages: or sdks: section")
    out = {}
    for name, body in _ENTRY.findall(text[start:end] + "\n"):
        version = re.search(r'^    version: "([^"]*)"$', body, re.MULTILINE)
        source = re.search(r"^    source: (\S+)$", body, re.MULTILINE)
        sha = re.search(r'^      sha256: "?([0-9a-f]{64})"?$', body, re.MULTILINE)
        if not version or not source:
            raise SbomError(f"pubspec.lock: {name} has no version or source")
        if source.group(1) == "hosted" and not sha:
            raise SbomError(f"pubspec.lock: hosted package {name} has no sha256")
        out[name] = {"version": version.group(1), "source": source.group(1),
                     "sha256": sha.group(1) if sha else None}
    if not out:
        raise SbomError("pubspec.lock lists no packages")
    return out


def flutter_version(text: str) -> str:
    found = re.search(r"^flutter (\d+\.\d+\.\d+)\s*$", text, re.MULTILINE)
    if not found:
        raise SbomError(".tool-versions pins no Flutter version")
    return found.group(1)


def assemble(trivy: dict, lock_text: str, tool_versions: str, version: str) -> dict:
    """Trivy's SBOM, checked against the lockfile and completed from it."""
    lock = locked(lock_text)
    flutter = flutter_version(tool_versions)
    components = trivy.get("components", [])
    packages = [c for c in components if str(c.get("purl", "")).startswith("pkg:pub/")]

    # Trivy writes a flat list, one entry per package. A nested list would go
    # unchecked, and a name listed twice would let one entry hide the other.
    nesting = sorted(c.get("name", "?") for c in components if c.get("components"))
    if nesting:
        raise SbomError(f"components that nest others: {nesting}")
    names = [c["name"] for c in packages]
    twice = sorted({n for n in names if names.count(n) > 1})
    if twice:
        raise SbomError(f"listed more than once: {twice}")

    seen = {c["name"]: c.get("version") for c in packages}
    missing = sorted(set(lock) - set(seen))
    extra = sorted(set(seen) - set(lock))
    other = sorted(n for n in set(seen) & set(lock) if seen[n] != lock[n]["version"])
    if missing or extra or other:
        raise SbomError(f"Trivy and pubspec.lock differ: missing {missing}, extra {extra}, other version {other}")

    sdk_locked = sorted(n for n, p in lock.items() if p["source"] == "sdk")
    sdk_zero = sorted(c["name"] for c in packages if c.get("version") == "0.0.0")
    if sdk_locked != sdk_zero:
        raise SbomError(f"SDK packages differ: pubspec.lock's source: sdk {sdk_locked}, Trivy's 0.0.0 {sdk_zero}")

    for c in packages:
        p = lock[c["name"]]
        if p["source"] == "sdk":
            c["version"] = flutter
            c["purl"] = f"pkg:pub/{c['name']}@{flutter}"
            c["properties"] = [*c.get("properties", []),
                               {"name": "trobar:version-from", "value": "the Flutter SDK pinned in .tool-versions"}]
        if p["sha256"]:
            c["hashes"] = [{"alg": "SHA-256", "content": p["sha256"]}]

    unversioned = sorted(c["name"] for c in packages if not c.get("version") or c["version"] == "0.0.0")
    if unversioned:
        raise SbomError(f"no version: {unversioned}")

    bom = dict(trivy)
    bom["specVersion"] = SPEC
    bom["components"] = packages
    meta = dict(bom.get("metadata") or {})
    meta["component"] = {"type": "application", "name": APP, "version": version,
                         "bom-ref": f"{APP}@{version}", "purl": f"pkg:generic/{APP}@{version}"}
    bom["metadata"] = meta
    # Trivy's dependency graph hangs off the lockfile's own entry, gone now.
    bom.pop("dependencies", None)
    return bom


def run_trivy(trivy: str) -> dict:
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp) / "trivy.cdx.json"
        result = subprocess.run(
            [trivy, "fs", "--quiet", "--format", "cyclonedx", "--output", str(out), str(LOCK)],
            capture_output=True, text=True)
        if result.returncode != 0:
            raise SbomError(f"trivy failed ({result.returncode}): {result.stderr.strip()}")
        bom = json.loads(out.read_text())
    if bom.get("specVersion") != SPEC:
        raise SbomError(f"trivy wrote CycloneDX {bom.get('specVersion')}, not {SPEC}")
    return bom


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("out_dir", type=Path)
    parser.add_argument("version", help="the release's version, as in its asset names")
    parser.add_argument("assets", nargs="+", help="the assets' final file names")
    parser.add_argument("--trivy", default="trivy")
    args = parser.parse_args(argv)
    try:
        bom = assemble(run_trivy(args.trivy), LOCK.read_text(), TOOL_VERSIONS.read_text(), args.version)
    except SbomError as e:
        print(f"sbom: {e}", file=sys.stderr)
        return 1
    args.out_dir.mkdir(parents=True, exist_ok=True)
    for asset in args.assets:
        path = args.out_dir / f"{Path(asset).name}.cdx.json"
        path.write_text(json.dumps(bom, indent=2) + "\n")
        print(f"sbom: {path.name}: {len(bom['components'])} packages, Flutter SDK at "
              f"{flutter_version(TOOL_VERSIONS.read_text())}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
