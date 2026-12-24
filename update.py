#!/usr/bin/env python3
"""Point release.json at the latest NInfer-all release. Uses the standard library only.

Exits without changes when already current. Exits non-zero, leaving release.json untouched,
when the release does not look as expected.
"""

import json
import os
import re
import sys
import urllib.request
from pathlib import Path

REPO = "iamwavecut/ninfer-all"
API = os.environ.get("NINFER_API_URL", f"https://api.github.com/repos/{REPO}/releases/latest")
RAW = os.environ.get("NINFER_RAW_URL", f"https://raw.githubusercontent.com/{REPO}")
RELEASE_FILE = Path(__file__).resolve().parent / "release.json"

# CUDA 12.9-only package; the dual "12.9-13.4" package does not match.
PART = re.compile(
    r"(?P<base>ninfer-linux-x64-cuda12\.9-sm(?P<arches>\d+a?(?:-\d+a?)*)-[0-9a-f]{12})"
    r"\.tar\.(?:zst|gz)\.(?P<volume>\d{3})"
)
MODEL_KEYS = {
    "model": "qwen4-35b-a3b-ud-iq4_xs",
    "iq4_nl": "qwen4-35b-a3b-ngram-iq4_nl",
    "q8_0": "qwen4-35b-a3b-ngram-q8_0",
    "bf16": "qwen4-35b-a3b-ngram-bf16",
}


def fail(message):
    sys.exit(f"update failed: {message}")


def get(url):
    request = urllib.request.Request(url, headers={"User-Agent": "ninfer-nix-updater"})
    token = os.environ.get("GITHUB_TOKEN")
    if token and url.startswith("https://api.github.com/"):
        request.add_unredirected_header("Authorization", f"Bearer {token}")
    with urllib.request.urlopen(request, timeout=60) as response:
        return response.read().decode()


def version_key(tag):
    match = re.fullmatch(r"(\d{4})-(\d{2})-(\d{2})\.(\d+)", tag)
    if not match:
        fail(f"unexpected tag format: {tag!r}")
    return tuple(int(x) for x in match.groups())


def binary_parts(assets):
    found = {}
    for name in assets:
        match = PART.fullmatch(name)
        if match and "86" in match["arches"].split("-"):
            found.setdefault(match["base"], []).append(name)
    if len(found) != 1:
        fail(f"expected one CUDA 12.9 sm_86 package, found {sorted(found)}")
    base, names = next(iter(found.items()))
    names.sort()
    volumes = [int(PART.fullmatch(n)["volume"]) for n in names]
    if volumes != list(range(1, len(names) + 1)):
        fail(f"missing archive volumes: {volumes}")

    manifest = assets.get(f"SHA256SUMS-{base}.txt")
    if not manifest:
        fail("checksum manifest missing")
    sums = {}
    for line in get(manifest["browser_download_url"]).splitlines():
        fields = line.split()
        if len(fields) == 2:
            sums[fields[1].lstrip("*")] = fields[0]

    listed = {n for n in sums if n.startswith(base + ".tar.")}
    if listed != set(names):
        fail("release assets and checksum manifest list different volumes")

    parts = []
    for name in names:
        sha = sums[name]
        if not re.fullmatch(r"[0-9a-f]{64}", sha):
            fail(f"bad checksum for {name}")
        digest = assets[name].get("digest")
        if digest and digest != f"sha256:{sha}":
            fail(f"GitHub digest and manifest disagree for {name}")
        parts.append({"name": name, "sha256": sha})
    return parts


def model_files(tag):
    entries = {}
    for line in get(f"{RAW}/{tag}/scripts/model-catalog.txt").splitlines():
        fields = line.split("|")
        if len(fields) == 10:
            key, _, repo, _, file, _, sha = fields[:7]
            entries[key] = {"repo": repo, "file": file, "sha256": sha}
    missing = [k for k in MODEL_KEYS.values() if k not in entries]
    if missing:
        fail(f"model catalog no longer lists {missing}")
    picked = {name: entries[key] for name, key in MODEL_KEYS.items()}
    for entry in picked.values():
        if not re.fullmatch(r"[0-9a-f]{64}", entry["sha256"]):
            fail(f"bad checksum for {entry['file']}")
        if not re.fullmatch(r"[\w.-]+/[\w.-]+", entry["repo"]) or not re.fullmatch(
            r"[\w.-]+", entry["file"]
        ):
            fail(f"unexpected model location: {entry['repo']}/{entry['file']}")
    return picked


def main():
    current = json.loads(RELEASE_FILE.read_text())
    release = json.loads(get(API))
    tag = release["tag_name"]
    if version_key(tag) <= version_key(current["version"]):
        print(f"already current: {current['version']} (latest is {tag})")
        return

    assets = {a["name"]: a for a in release["assets"]}
    parts = binary_parts(assets)
    files = model_files(tag)
    updated = {
        "version": tag,
        "parts": parts,
        "model": files.pop("model"),
        "tables": files,
    }
    temporary = RELEASE_FILE.with_suffix(".tmp")
    temporary.write_text(json.dumps(updated, indent=2) + "\n")
    temporary.replace(RELEASE_FILE)
    print(f"updated {current['version']} -> {tag}")


if __name__ == "__main__":
    main()
