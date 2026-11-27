#!/usr/bin/env python3
"""Fetch the official compact yt-dlp release and verify its published SHA-256."""
import hashlib
import json
import os
from pathlib import Path
import ssl
import urllib.request

root = Path(__file__).resolve().parent.parent
destination = root / ".tools"
destination.mkdir(exist_ok=True)

def fetch(url):
    request = urllib.request.Request(url, headers={"User-Agent": "Soundz-build"})
    # Python.org installs can lack their optional CA setup; use macOS's CA bundle.
    context = ssl.create_default_context(cafile="/etc/ssl/cert.pem" if Path("/etc/ssl/cert.pem").exists() else None)
    with urllib.request.urlopen(request, timeout=45, context=context) as response:
        return response.read()

release = json.loads(fetch("https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest"))
assets = {asset["name"]: asset["browser_download_url"] for asset in release["assets"]}
binary = fetch(assets["yt-dlp"])
sums = fetch(assets["SHA2-256SUMS"]).decode()
expected = next(line.split()[0] for line in sums.splitlines() if line.split()[-1].lstrip("*") == "yt-dlp")
if hashlib.sha256(binary).hexdigest() != expected:
    raise SystemExit("SHA-256 mismatch; extractor was not installed")
temporary = destination / "yt-dlp.tmp"
temporary.write_bytes(binary)
temporary.chmod(0o755)
os.replace(temporary, destination / "yt-dlp")
tag = release["tag_name"]
for name in ("LICENSE", "THIRD_PARTY_LICENSES.txt"):
    (destination / name).write_bytes(fetch(f"https://raw.githubusercontent.com/yt-dlp/yt-dlp/{tag}/{name}"))
(destination / "version").write_text(tag + "\n")
print(f"yt-dlp {tag} verified · {len(binary) / 1024 / 1024:.1f} MiB · {destination / 'yt-dlp'}")
