"""Opt-in update worker. Run by the pinned renewal helper, never from the downloaded sources.

A request is valid only inside the paired TV's app container. Both ends read
the same public manifest. The Mac compiles only hashed App and Core sources
with its locally approved project, dependencies and build scripts.
"""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile
import time

ORIGIN = 'https://raw.githubusercontent.com/dazzopardi09/Luma/main/'
PROJECT = 'Luma.xcodeproj/project.pbxproj'
RECIPE = (PROJECT, 'Scripts/environment.sh', 'Scripts/deps.sh', 'build.sh', 'fetch.py',
          'Tests/Icon.py', 'Info.plist', 'Branding/Assets.car')
PATH = re.compile(r'(?:App/[A-Za-z0-9_]+\.swift|Core/[A-Za-z0-9_]+\.[hm])')
VERSION = re.compile(rb'CURRENT_PROJECT_VERSION = "([0-9]+)";')
HEX = re.compile('[a-f0-9]{64}')
REQUEST = 'Library/Caches/LumaUpdate.json'
RESPONSE = 'Library/Caches/LumaUpdateStatus.json'


class UpdateError(Exception):
    pass


class Manual(UpdateError):
    pass


def need(value, reason='Update check failed.'):
    if not value:
        raise UpdateError(reason)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def save(path, data):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
        f.write(data)
        f.flush()
        os.fsync(f.fileno())
    os.replace(f.name, path)


def local(root, rel):
    p = root / rel
    need(p.resolve() == p and p.is_file(), 'Missing or linked build file.')
    return p.read_bytes()


def sources(root):
    return sorted(str(p.relative_to(root)) for parent in ('App', 'Core')
                  for p in (root / parent).iterdir() if PATH.fullmatch(str(p.relative_to(root))))


def recipe(root):
    # Xcode may insert a local team or Trakt ID. Neither belongs in a release.
    parts = {}
    for rel in RECIPE:
        b = local(root, rel)
        if rel == PROJECT:
            b = VERSION.sub(b'CURRENT_PROJECT_VERSION = "";', b)
            b = re.sub(rb'(?m)^\s*DEVELOPMENT_TEAM = [^;\n]*;\n', b'', b)
            b = re.sub(rb'LUMA_TRAKT_CLIENT_ID = [^;\n]*;', b'LUMA_TRAKT_CLIENT_ID = "";', b)
        parts[rel] = sha(b)
    return sha(json.dumps(parts, sort_keys=True).encode())


def make_manifest(root, notes):
    values = VERSION.findall(local(root, PROJECT))
    need(len(values) == 2 and len(set(values)) == 1)
    data = dict(schema=1, build=int(values[0]), notes=notes, recipe=recipe(root),
                files={p: sha(local(root, p)) for p in sources(root)})
    raw = (json.dumps(data, indent=2, ensure_ascii=False) + '\n').encode()
    parse(raw)
    return raw


def parse(raw):
    need(0 < len(raw) <= 65536)
    m = json.loads(raw)
    need(m['schema'] == 1 and type(m['build']) is int and 0 < m['build'] <= 999999)
    need(isinstance(m['notes'], list) and 1 <= len(m['notes']) <= 3)
    need(all(isinstance(n, str) and n.isprintable() and 0 < len(n) <= 88 for n in m['notes']))
    need(HEX.fullmatch(m['recipe']) and isinstance(m['files'], dict) and 0 < len(m['files']) <= 300)
    need(all(PATH.fullmatch(p) and HEX.fullmatch(h) for p,h in m['files'].items()))
    return m


def get(rel):
    need(rel == 'Updates.json' or PATH.fullmatch(rel))
    result = subprocess.run(['/usr/bin/curl', '-q', '--proto', '=https', '--fail', '--silent',
                             '--max-filesize', '2097152', '--connect-timeout', '6', '--max-time', '15',
                             '--write-out', '%{http_code}', ORIGIN + rel], capture_output=True, timeout=18)
    need(result.returncode == 0 and result.stdout.endswith(b'200'), 'Cannot reach the Luma release.')
    return result.stdout[:-3]


def prepare(root, kit):
    # Only a user-initiated setup can copy a new build recipe. No git pull,
    # Xcode user schemes, remote build settings, signing keys or personal files.
    kit.mkdir(mode=0o700)
    for rel in list(RECIPE) + sources(root):
        target = kit / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        save(target, local(root, rel))
    return recipe(kit)


def sync(kit, pinned, manifest, fetch=get):
    if manifest['recipe'] != pinned or recipe(kit) != pinned or sorted(manifest['files']) != sources(kit):
        raise Manual('Build tools or source layout changed. Use Xcode and enable again.')
    for rel, digest in manifest['files'].items():
        if sha(local(kit, rel)) != digest:
            data = fetch(rel)
            need(sha(data) == digest, 'Release changed during download. Try again later.')
            save(kit / rel, data)
    text, count = VERSION.subn(b'CURRENT_PROJECT_VERSION = "' + str(manifest['build']).encode() + b'";',
                               local(kit, PROJECT))
    need(count == 2)
    save(kit / PROJECT, text)
    need(recipe(kit) == pinned and all(sha(local(kit, p)) == h for p,h in manifest['files'].items()))


def build(kit):
    env = {k: os.environ[k] for k in ('DEVELOPER_DIR','LANG','USER') if k in os.environ}
    cache = kit / '.build'
    cache.mkdir(exist_ok=True)
    need(not cache.is_symlink())
    for name in ('home', 'tmp', 'clang', 'swift'):
        (cache / name).mkdir(exist_ok=True)
    config = cache / 'Updates.xcconfig'
    save(config, ('COMPILER_INDEX_STORE_ENABLE = NO\nCLANG_MODULE_CACHE_PATH = '+str(cache/'clang')+
                  '\nSWIFT_MODULE_CACHE_PATH = '+str(cache/'swift')+'\nMODULE_CACHE_DIR = '+str(cache/'clang')+'\n').encode())
    env.update(PATH='/usr/bin:/bin:/usr/sbin:/sbin', HOME=str(cache/'home'), CFFIXED_USER_HOME=str(cache/'home'),
               TMPDIR=str(cache/'tmp')+'/', XCODE_XCCONFIG_FILE=str(config), PYTHONDONTWRITEBYTECODE='1')
    try:
        p = subprocess.run(['/bin/bash', 'build.sh', 'tv'], cwd=kit, env=env, stdin=subprocess.DEVNULL,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=1000)
    finally:
        for folder in cache.glob('test-??????'):
            if folder.is_dir() and not folder.is_symlink():
                shutil.rmtree(folder)
    need(p.returncode == 0,'Build failed. Check Xcode and the tvOS platform.')
    return cache / 'Products/Debug-appletvos/Luma.app'


def check_request(data, old, release, digest, now):
    need(len(data) < 1024)
    req = json.loads(data)
    need(re.fullmatch('[A-F0-9]{8}(-[A-F0-9]{4}){3}-[A-F0-9]{12}',req['id']))
    need(type(req['time']) is int and abs(now - req['time']) <= 12)
    need(req['from'] == int(old) < release['build'] == req['build'] and req['digest'] == digest)
    need(type(req['ready']) is bool)
    return req


class Bridge:
    def __init__(self, folder, device, bundle, devices):
        self.folder = folder
        self.devices = devices
        self.args = ('--device', device, '--domain-type', 'appDataContainer', '--domain-identifier', bundle)

    def read(self):
        with tempfile.TemporaryDirectory(dir=self.folder) as tmp:
            dest = Path(tmp)/'request'
            self.devices('device','copy','from',*self.args,'--source',REQUEST,'--destination',dest)
            need(dest.is_file() and not dest.is_symlink() and dest.stat().st_size < 1024)
            return dest.read_bytes()

    def send(self, token, phase):
        with tempfile.TemporaryDirectory(dir=self.folder) as tmp:
            path = Path(tmp)/'status'
            save(path, json.dumps(dict(id=token,phase=phase)).encode())
            self.devices('device','copy','to',*self.args,'--source',path,'--destination',RESPONSE)


def process(bridge, old, kit, pinned, guard, sign, install, fetch=get, compile_app=build, clock=time.time):
    raw = fetch('Updates.json')
    release = parse(raw)
    if release['build'] <= int(old):
        return 'No newer release.'
    def read():
        return check_request(bridge.read(), old, release, sha(raw), int(clock()))
    try:
        req = read()
    except Exception:
        return 'No current TV request.'
    token = req['id']
    need(not req['ready'])
    def confirm():
        answer = read()
        need(answer['id'] == token, 'Update cancelled.')
        return answer['ready']
    try:
        guard()
        bridge.send(token,'building')
        sync(kit,pinned,release,fetch)
        need(not confirm())
        raw_app = compile_app(kit)
        need(not confirm())
        bridge.send(token,'signing')
        candidate = sign(raw_app,str(release['build']))
        guard()
        need(not confirm())
        bridge.send(token,'ready')
        # A fresh acknowledgement is possible only on the active update screen.
        for _ in range(12):
            time.sleep(0.5)
            if confirm():
                guard()
                need(confirm())
                install(candidate)
                return 'Updated and verified on Apple TV.'
        raise UpdateError('No install confirmation from the TV.')
    except Exception as exc:
        try:
            bridge.send(token,'manual' if isinstance(exc,Manual) else 'failed')
        except Exception:
            pass
        raise


def signed_copy(raw, target, old, number, profile, identity, rights, verify):
    """Carry forward the installed identity, entitlements and local configuration."""
    verify(old)
    previous = plistlib.loads(local(old,'Info.plist'))
    meta = plistlib.loads(local(raw,'Info.plist'))
    need(meta['CFBundleVersion'] == number and int(number) > int(previous['CFBundleVersion']))
    need(meta['CFBundleExecutable']=='Luma' and 'AppleTVOS' in meta['CFBundleSupportedPlatforms'])
    need(set(p.name for p in raw.iterdir()) == {'Info.plist','Luma','Assets.car','PkgInfo'})
    need(previous['CFBundleExecutable'] in ('Luma','LumaTV'))
    meta.update({k: previous[k] for k in ['CFBundleIdentifier','CFBundleExecutable','CFBundleName']})
    meta['LumaTraktClientID'] = previous.get('LumaTraktClientID','')
    with tempfile.TemporaryDirectory(dir=target.parent) as tmp:
        app = Path(tmp)/target.name
        app.mkdir()
        for f in ['Assets.car','PkgInfo']:
            save(app/f, local(raw,f))
        save(app/'Info.plist',plistlib.dumps(meta))
        binary = app/meta['CFBundleExecutable']
        save(binary,local(raw,'Luma'))
        binary.chmod(0o700)
        shutil.copyfile(profile,app/'embedded.mobileprovision')
        ent = Path(tmp)/'rights.plist'
        save(ent,plistlib.dumps(rights))
        result = subprocess.run(['/usr/bin/codesign','--force','--timestamp=none','--sign',identity,
                                 '--entitlements',ent,'--generate-entitlement-der',app],
                                capture_output=True,timeout=60)
        need(result.returncode == 0, 'Could not sign. Unlock your Mac and check Xcode.')
        verify(app)
        need(not target.exists())
        app.rename(target)
    return target


if __name__ == '__main__':
    import sys
    root = Path(__file__).resolve().parents[1]
    if sys.argv[1:2] != ['--release'] or len(sys.argv)<3:
        sys.exit('Maintainer use: --release "Short release note" ["Another change"]')
    save(root/'Updates.json',make_manifest(root,sys.argv[2:]))
