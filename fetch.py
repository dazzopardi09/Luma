"""Fetch verified media dependencies. Run by the build, or use python3 fetch.py."""
import hashlib
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent
VENDOR = ROOT / "Vendor"
CACHE = ROOT / ".build" / "downloads"
# Archive SHA-256 values are fixed here. No trust in a mutable branch or API response.
PINS = {
    "AetherEngine": (
        "https://codeload.github.com/superuser404notfound/AetherEngine/tar.gz/e822abff1bfe833a26e0a6be17697e09f738e012",
        "838d6c7369d703d38ebfb2e0866921370f8e986e07ccade0f2dd353ef0d57519"),
    "LibTrueHD": (
        "https://codeload.github.com/superuser404notfound/LibTrueHD/tar.gz/73bee84d7ac7b8619db570e36490b92761fe91a6",
        "dcde1b2639e460a7022705031ebae4b7588de1f1db0e3aa7e2b0a697e8e412eb"),
    "smb": (
        "https://codeload.github.com/sahlberg/libsmb2/tar.gz/aff9fa6ba9f41cfd3c15d184554601ec3f6d8d03",
        "c929d7ce65a64c572f35e21d5fe6102928d697c15e7d20354b8267a2398395ba"),
    "Libdovi.xcframework": (
        "https://github.com/mpvkit/libdovi-build/releases/download/3.3.2/Libdovi.xcframework.zip",
        "e693e239808350868e79c5448ef9f02e2716bc822dd8632a41a368a1eae5ca7d"),
    "ffmpeg": (
        "https://ffmpeg.org/releases/ffmpeg-8.1.4.tar.xz",
        "8155bdaf6640bfcec206d543a152832d1737a225eb64edf7d9e4f912f0f04bac"),
}


def archive(name, url, sha):
    path = CACHE / sha
    if not path.exists():
        print("Downloading", name, flush=True)
        with tempfile.TemporaryDirectory(dir=CACHE) as tmp:
            part = Path(tmp) / "archive"
            subprocess.run(["/usr/bin/curl", "-q", "--proto", "=https", "--proto-redir", "=https",
                            "-fsSL", "--retry", "3", "--retry-all-errors", "--connect-timeout", "20", "--max-time", "300",
                            "-o", str(part), url], check=True)
            if hashlib.sha256(part.read_bytes()).hexdigest() != sha:
                raise ValueError("Verification failed for " + name + ". Download discarded.")
            os.replace(part, path)
    if path.is_symlink() or hashlib.sha256(path.read_bytes()).hexdigest() != sha:
        raise ValueError("Damaged download. Remove .build/downloads and retry.")
    return path


def prepare():
    for folder in (VENDOR, ROOT / ".build", CACHE):
        if folder.is_symlink():
            raise ValueError("Move the symbolic link aside before building: " + str(folder))
        folder.mkdir(exist_ok=True)
    for name, (url, sha) in PINS.items():
        target = VENDOR / name
        stamp = target / ".luma-revision"
        if target.is_symlink() or stamp.is_symlink():
            raise ValueError("Expected local directory for " + name)
        if stamp.is_file() and stamp.read_text() == sha:
            continue  # Keep local source edits for people rebuilding a library.
        if target.exists():
            raise ValueError("Move the existing Vendor/" + name + " aside and try again.")
        path = archive(name, url, sha)
        with tempfile.TemporaryDirectory(dir=VENDOR) as tmp:
            stage = Path(tmp) / "stage"
            stage.mkdir()
            if name == "Libdovi.xcframework":
                subprocess.run(["/usr/bin/unzip", "-oq", str(path), "-d", str(stage)], check=True)
                stage = stage / name
            else:
                subprocess.run(["/usr/bin/tar", "-xf", str(path), "--strip-components", "1",
                                "-C", str(stage)], check=True)
            (stage / ".luma-revision").write_text(sha)
            os.rename(stage, target)
        print(name, "verified", flush=True)


if __name__ == "__main__":
    try:
        prepare()
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        raise SystemExit("error: Luma could not prepare its libraries. " + str(exc))
