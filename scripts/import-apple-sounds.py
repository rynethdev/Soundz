#!/usr/bin/env python3
"""Import original background-sound clips from this Mac's Apple asset catalog."""
from concurrent.futures import ThreadPoolExecutor
import hashlib
import io
import json
from pathlib import Path
import plistlib
import shutil
import ssl
import urllib.request
import zipfile

ROOT = Path(__file__).resolve().parent.parent
ASSETS = Path("/System/Library/AssetsV2/com_apple_MobileAsset_ComfortSoundsAssets")
DESTINATION = ROOT / ".local-audio"
MAPPING = {"rain": "Rain", "ocean": "Ocean", "fire": "Fire", "brown": "BrownNoise", "pink": "PinkNoise", "white": "WhiteNoise"}
CONTEXT = ssl.create_default_context(cafile="/etc/ssl/cert.pem")

def request(url, headers=None):
    return urllib.request.urlopen(urllib.request.Request(url, headers=headers or {}), context=CONTEXT, timeout=45)

class RemoteZip(io.RawIOBase):
    """Read only the selected clip, without downloading a 60+ MB sound pack."""
    def __init__(self, url, length):
        self.url, self.length, self.position = url, length, 0
    def readable(self): return True
    def seekable(self): return True
    def tell(self): return self.position
    def seek(self, offset, whence=0):
        self.position = offset if whence == 0 else self.position + offset if whence == 1 else self.length + offset
        if self.position < 0: raise ValueError("Negative offset")
        return self.position
    def read(self, size=-1):
        if self.position >= self.length: return b""
        end = min(self.length, self.position + size) if size >= 0 else self.length
        if end <= self.position: return b""
        with request(self.url, {"Range": f"bytes={self.position}-{end-1}"}) as response:
            if response.status != 206:
                raise OSError("Apple's server did not honor the requested byte range")
            data = response.read()
        self.position += len(data)
        return data

def first_clip(names, apple_name):
    candidates = [name for name in names if Path(name).suffix.lower() in (".m4a", ".caf", ".wav")
                  and Path(name).stem.lower().startswith(apple_name.lower())]
    if not candidates: raise ValueError(f"No original audio found for {apple_name}")
    return min(candidates, key=lambda name: (len(Path(name).stem), Path(name).name))

catalog_path = ASSETS / "com_apple_MobileAsset_ComfortSoundsAssets.xml"
catalog = plistlib.loads(catalog_path.read_bytes())
DESTINATION.mkdir(exist_ok=True)

def import_sound(pair):
    name, apple_name = pair
    local = list(ASSETS.glob(f"*.asset/AssetData/{apple_name}*.m4a"))
    target = DESTINATION / f"{name}.m4a"
    if local:
        clip = Path(first_clip([str(path) for path in local], apple_name))
        shutil.copyfile(clip, target)
        source = str(clip)
    else:
        asset = max((entry for entry in catalog["Assets"] if entry.get("SoundName") == apple_name),
                    key=lambda entry: entry.get("CompatibilityVersion", 0))
        source = asset["__BaseURL"] + asset["__RelativePath"]
        with zipfile.ZipFile(RemoteZip(source, asset["_DownloadSize"])) as archive:
            clip = first_clip(archive.namelist(), apple_name)
            # ZipFile validates the entry CRC; HTTPS uses the system CA bundle.
            target.write_bytes(archive.read(clip))
    entry = {"sound": name, "appleSound": apple_name, "originalClip": str(clip), "source": source,
             "sha256": hashlib.sha256(target.read_bytes()).hexdigest(), "bytes": target.stat().st_size}
    print(f"{apple_name}: original imported · {entry['bytes'] / 1024 / 1024:.1f} MiB", flush=True)
    return entry

with ThreadPoolExecutor(max_workers=3) as pool:
    imported = list(pool.map(import_sound, MAPPING.items()))
(DESTINATION / "provenance.json").write_text(json.dumps(imported, ensure_ascii=False, indent=2) + "\n")
print("Ready: six original Apple clips. Rebuild Soundz to include them.")
