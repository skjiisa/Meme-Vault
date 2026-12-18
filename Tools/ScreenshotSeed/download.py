"""Download the seed photos listed in seed.json into ./photos (skips existing).

Usage: python3 download.py
"""
import json
import os
import time
import urllib.error
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
UA = "PhotoSeed/1.0 (simulator test data)"


def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    for attempt in range(6):
        try:
            with urllib.request.urlopen(req, timeout=120) as r:
                return r.read()
        except urllib.error.HTTPError as e:
            if e.code not in (429, 503):
                raise
            time.sleep(5 * (attempt + 1))
    raise RuntimeError("gave up: " + url)


def main():
    manifest = json.load(open(os.path.join(HERE, "seed.json")))
    os.makedirs(os.path.join(HERE, "photos"), exist_ok=True)
    for p in manifest["photos"]:
        path = os.path.join(HERE, p["file"])
        if os.path.exists(path):
            continue
        data = get(p["url"])
        if data[:3] != b"\xff\xd8\xff":
            raise RuntimeError("not a JPEG: " + p["url"])
        with open(path, "wb") as f:
            f.write(data)
        print("downloaded", p["file"])
        time.sleep(1.0)  # Wikimedia rate-limits bursts


if __name__ == "__main__":
    main()
