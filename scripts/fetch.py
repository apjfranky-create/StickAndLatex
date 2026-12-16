"""Fetch the pinned runtime and model, validating cached and new files alike."""

import argparse
import hashlib
import json
import subprocess
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parent.parent
CACHE = ROOT / ".build" / "cache"
VERSION = "1.32.0"
RUNTIME = f"onnxruntime-osx-arm64-{VERSION}.tgz"
RUNTIME_SHA = "8ddca23f532b9d4fbb279ba9b08dab6c0ac94fdc9aec2eb44a1db7049216c043"


def digest(path):
    result = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            result.update(chunk)
    return result.hexdigest()


def fetch(job):
    path, url, expected = job
    if path.is_file() and digest(path) == expected:
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    print(f"Downloading {path.name}", flush=True)
    with TemporaryDirectory(dir=path.parent) as tmp:
        part = Path(tmp) / path.name
        subprocess.run(["curl", "-q", "--proto", "=https", "-fsSL", "--retry", "3",
                        "--connect-timeout", "20", "--max-time", "360",
                        "-o", str(part), url], check=True)
        if digest(part) != expected:
            raise ValueError(f"SHA-256 mismatch for {path.name}")
        part.replace(path)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--model-only", action="store_true", help="Skip the macOS runtime")
    args = parser.parse_args()
    manifest = json.loads((ROOT / "model-manifest.json").read_text())
    url = f"https://huggingface.co/{manifest['repository']}/resolve/{manifest['revision']}"
    jobs = [] if args.model_only else [(CACHE / RUNTIME,
             f"https://github.com/microsoft/onnxruntime/releases/download/v{VERSION}/{RUNTIME}",
             RUNTIME_SHA)]
    for name, expected in manifest["sha256"].items():
        if Path(name).name != name or name in ("", ".."):
            raise ValueError(f"Invalid filename {name}")
        jobs.append((CACHE / "model" / name, f"{url}/{name}", expected))
    with ThreadPoolExecutor(max_workers=4) as pool:
        list(pool.map(fetch, jobs))
    print(f"Verified {len(jobs)} pinned downloads.")


if __name__ == "__main__":
    main()
