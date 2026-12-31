"""Check what will be shared, using the Git index rather than local build folders."""
import hashlib
import re
import subprocess
import xml.etree.ElementTree as xml
from pathlib import Path
import os

os.chdir(Path(__file__).resolve().parents[1])


def git(*args):
    return subprocess.check_output(["git", *args])


def require(value, message):
    if not value:
        raise SystemExit("FAIL " + message)


def read(name):
    return git("show", ":" + name)


entries = git("ls-files", "--stage", "-z").decode().split("\0")
names = set()
for entry in filter(None, entries):
    meta, path = entry.split("\t", 1)
    mode, oid, stage = meta.split()
    require(mode in {"100644", "100755"} and stage == "0", "non-source entry " + path)
    if path in {"Renew Luma.command", "Connect ChatGPT.command"}:
        require(mode == "100755", "setup command must be executable")
    names.add(path)

required = {"Connect ChatGPT.command", "Scripts/link_plan.py", ".github/ISSUE_TEMPLATE/bug_report.md", ".github/ISSUE_TEMPLATE/feature_request.md",
            "App/LibraryActions.swift", "Tests/LibraryActionsCheck.swift",
            ".gitignore", "README.md", "AI-INSTALL.md", "INSTALL.md", "CONTRIBUTING.md",
            "THIRD_PARTY.md", "LICENSE.md", "Info.plist", "build.sh", "fetch.py",
            "Renew Luma.command", "Scripts/renew_luma.py", "Scripts/update_luma.py", "Updates.json", "Tests/UpdateCheck.py", "App/SoftwareUpdate.swift", "Tests/RenewalCheck.py",
            "docs/Luma-Setup.mp4", "docs/Luma-Setup.jpg", "docs/Luma-Setup.srt", "docs/VIDEO.md",
            "Luma.xcodeproj/project.pbxproj", "Luma.xcodeproj/xcshareddata/xcschemes/Luma.xcscheme",
            "App/Luma.swift", "App/PlexSportStream.swift", "Core/Player.m", "Branding/Assets.car",
            "Branding/Icon.swift", "Scripts/environment.sh", "Scripts/deps.sh", "Scripts/pair_shield.py", "Tests/SportsPlayer.fixture"}
require(required <= names, "missing files " + str(required - names))
allowed = re.compile(r"(?:App/(?!Review\.swift)[^/]+\.swift|Core/[^/]+\.[hm]|Tests/(?!renew\.py)[^/]+\.(?:m|py|swift|sh)|(?:Branding|Scripts)/[^/]+\.sh)")
pinned = {
    "docs/Luma-Setup.srt": "ce88f7ce7eba1800d57a7f8139db6ce9636701450910a35b099c41ee1eb4f321",
    "docs/Luma-Setup.mp4": "6c773f681695d8dbf1295540466746269fb38c4fcc9a0a3fc812c6a8cb5987e6",
    "docs/Luma-Setup.jpg": "3eed18a97f7ed65e5d02be58c38bde2f477cd4cf4d3b503cd03823f12bafbb56",
    "Branding/Assets.car": "2affead61c3637d1c112ce2aada0cdf1d1910c4b934cf194607628966c6832e0",
    "LICENSE.md": "c0ea4a896d2c8c394b29f9427589996db826cd501c512279ff0ed3ef48fabbe5",
}
# Media and guide files: "SHA-256  path" lines, one per reviewed file.
listed = [line.split("  ", 1) for line in read("docs/release-media.sha256").decode().splitlines()]
media = {path: digest for digest, path in listed}
require(len(media) == len(listed) and all(re.fullmatch(r"docs/(?:media|guide)/[\w./-]+", p) for p in media), "bad media list")
require(set(media) <= names, "missing media " + str(set(media) - names))
binary = {p for p in media if p.endswith((".mp4", ".jpg", ".pdf"))}
pinned.update({p: media[p] for p in binary})
for p in set(media) - binary:
    require(hashlib.sha256(read(p)).hexdigest() == media[p], "changed " + p)
required |= set(media) | {"docs/release-media.sha256"}

for name in sorted(names):
    require(name in required or allowed.fullmatch(name), "unreviewed path " + name)
    data = read(name)
    if name in pinned:
        require(hashlib.sha256(data).hexdigest() == pinned[name], "changed " + name)
        continue
    body = data.decode()
    # Reject obvious local paths, profiles and credentials. Also review diffs manually.
    for pattern in (r"/(?:Users|Volumes|mnt/user)/", r"-----BEGIN [A-Z ]*PRIVATE KEY-----",
                    r"(?i)\b(?:gh[pousr]_|github_pat_)[A-Za-z0-9_]{20,}",
                    r"(?i)X-Plex-Token=[a-z0-9_-]{12,}", r"(?i)https?://[^\s/:]+:[^\s/@]+@"):
        require(not re.search(pattern, body), "private data pattern in " + name)
    if name.endswith(".md"):
        for link in re.findall(r"\]\(([^)#\s]+)(?:#[^)]*)?\)", body):
            target = os.path.normpath(os.path.join(os.path.dirname(name), link))
            directory = link.endswith("/") and any(path.startswith(target + "/") for path in names)
            require(link.startswith("https://") or target in names or directory, "broken link " + link)
    if name.endswith((".sh", ".command")):
        subprocess.run(["/bin/bash", "-n"], input=data, check=True)

project = read("Luma.xcodeproj/project.pbxproj").decode()
scheme = xml.fromstring(read("Luma.xcodeproj/xcshareddata/xcschemes/Luma.xcscheme"))
for b in scheme.iter("BuildableReference"):
    require(b.attrib["BlueprintIdentifier"] + " = {" in project, "invalid scheme reference")
for name in names:
    if name.startswith("App/") or name == "Core/Player.m":
        require('path = "' + name + '";' in project, "missing project source " + name)
require(not re.search(r"\b(?:DEVELOPMENT_TEAM|PROVISIONING_PROFILE_SPECIFIER)\s*=", project),
        "personal signing data in Xcode project")
require(project.count('LUMA_TRAKT_CLIENT_ID = "";') == 2, "private Trakt configuration")
require(project.count('CODE_SIGN_STYLE = "Automatic";') == 2, "automatic signing missing")
require(project.count("app.lumaplayer.tv.t$(DEVELOPMENT_TEAM)") == 2, "unexpected identifier")
require("PlexSportStream" in read("Tests/episodes.sh").decode(), "missing episode test dependency")
print("PASS", len(names), "tracked files. Paths, shell syntax, source references, licence, icon and setup media checked.")
