"""Opt-in, single-user renewal for an existing Xcode install of Luma on tvOS.

Run interactively after Xcode Run. The login job runs its own pinned copy.
Only refresh() can replace an app. Never fetch code, launch an app or unpair a TV.
"""
import datetime as dt
import fcntl
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
import uuid

LABEL = 'app.lumaplayer.tv.personal-renewal'
ROOT = Path.home() / 'Library/Application Support/Luma Renewal'
AGENT = Path.home() / 'Library/LaunchAgents' / (LABEL + '.plist')
STATE = ROOT / 'state.json'
WORKER = ROOT / 'check.py'
DOMAIN = 'gui/' + str(os.getuid())
DAY = 86400
XCRUN = '/usr/bin/xcrun'
SIGN = '/usr/bin/codesign'
WAIT = 'Waiting for the paired TV. Check network access, Developer Mode and pairing.'
STALE = 'Installation changed. Check the TV and use Enable again after your own Xcode Run.'


class Hold(Exception):
    """A safe, user-facing reason to stop before making further changes."""


def require(value, message):
    if not value:
        raise Hold(message)


def run(*args, error, timeout=45, cwd=None):
    try:
        p = subprocess.run(args, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                           stderr=subprocess.PIPE, timeout=timeout, cwd=cwd)
    except (OSError, subprocess.TimeoutExpired):
        raise Hold(error)
    if p.returncode:
        detail = (p.stdout + p.stderr).lower()
        if any(x in detail for x in (b'no accounts:', b'sign in again', b'log in again',
                                    b'session has expired', b'invalid credentials in keychain')):
            raise Hold('Sign in again in Xcode Settings > Apple Accounts.')
        if b'user interaction is not allowed' in detail or b'errsecinternalcomponent' in detail:
            raise Hold('Unlock the Mac and check signing access with Run in Xcode.')
        raise Hold(error)
    return p.stdout


def write(path, data):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
        f.write(data)
        f.flush()
        os.fsync(f.fileno())
    os.replace(f.name, path)


def save(state):
    write(STATE, json.dumps(state, sort_keys=True).encode())


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def profile(path):
    # Verify the CMS chain using the system's Apple roots without importing certificates.
    with tempfile.TemporaryDirectory(dir=ROOT) as tmp:
        roots = Path(tmp) / 'roots.pem'
        roots.write_bytes(run('/usr/bin/security', 'find-certificate', '-a', '-p', '-c',
                              'Apple Root', '/System/Library/Keychains/SystemRootCertificates.keychain',
                              error='Cannot read Apple roots.'))
        data = run('/usr/bin/openssl', 'smime', '-verify', '-inform', 'DER', '-CAfile', roots,
                   '-purpose', 'any', '-in', path, error='Cannot verify the Apple profile.')
    return plistlib.loads(data)


def expiry(p):
    return int(p['ExpirationDate'].replace(tzinfo=dt.timezone.utc).timestamp())


def check_profile(p, cfg):
    team, bundle = cfg['team'], cfg['bundle']
    rights = p.get('Entitlements', {})
    require(re.fullmatch(r'[A-Z0-9]{10}', team) and
            re.fullmatch(r'app\.lumaplayer\.tv\.t' + team + r'[a-zA-Z0-9.-]*', bundle) and
            p.get('Platform') == ['tvOS'] and p.get('TeamIdentifier') == [team] and
            rights.get('application-identifier') == team + '.' + bundle and
            rights.get('com.apple.developer.team-identifier') == team and
            rights.get('get-task-allow') is True and p.get('DeveloperCertificates') and
            cfg['udid'] in p.get('ProvisionedDevices', []),
            'The profile must match the Luma app, team and selected Apple TV.')


def identity(p):
    ids = run('/usr/bin/security', 'find-identity', '-v', '-p', 'codesigning',
              error='Check your login Keychain.')
    fingerprints = re.findall(rb'\b([A-F0-9]{40}) "Apple Development:', ids)
    for cert in p['DeveloperCertificates']:
        # security and codesign use the certificate's SHA-1 fingerprint as its key name.
        mark = hashlib.sha1(cert).hexdigest().upper()
        if mark.encode() in fingerprints:
            return mark
    raise Hold('No matching Apple Development signing key. Check your account in Xcode.')


def verify(app):
    run(SIGN, '--verify', '--deep', '--strict', app, error='Invalid signature. Run Luma in Xcode first.')


def rights(app):
    return plistlib.loads(run(SIGN, '-d', '--entitlements', ':-', app,
                              error='Cannot read the app’s signed entitlements.'))


def resources(app):
    return {str(f.relative_to(app)): digest(f) for f in app.rglob('*') if f.is_file()
            and str(f.relative_to(app)) not in ('Luma', 'embedded.mobileprovision',
                                                '_CodeSignature/CodeResources')}


def examine(app, udid):
    require(app.name == 'Luma.app' and app.is_dir() and not app.is_symlink()
            and not any(f.is_symlink() for f in app.rglob('*')), 'Choose the built Luma.app.')
    verify(app)
    info = plistlib.loads((app / 'Info.plist').read_bytes())
    require(info.get('CFBundleExecutable') == 'Luma' and info.get('CFBundleDisplayName') == 'Luma'
            and 'AppleTVOS' in info.get('CFBundleSupportedPlatforms', []), 'Choose the tvOS Luma build.')
    p = profile(app / 'embedded.mobileprovision')
    cfg = dict(team=p['TeamIdentifier'][0], bundle=info['CFBundleIdentifier'], udid=udid,
               build=str(info['CFBundleVersion']), expires=expiry(p), binary=digest(app / 'Luma'),
               original=digest(app / 'embedded.mobileprovision'), files=resources(app))
    check_profile(p, cfg)
    actual = rights(app)
    for key in ('application-identifier', 'com.apple.developer.team-identifier', 'get-task-allow'):
        require(actual.get(key) == p['Entitlements'][key], 'App and profile disagree.')
    return cfg


def stage(app, folder, new_file, cfg, minimum):
    require(digest(app / 'Luma') == cfg['binary'] and resources(app) == cfg['files']
            and digest(app / 'embedded.mobileprovision') == cfg['original'], STALE)
    verify(app)
    p = profile(new_file)
    check_profile(p, cfg)
    require(expiry(p) > minimum, 'Apple has not extended the profile yet. Will retry.')
    copy = folder / 'Luma.app'
    shutil.copytree(app, copy)
    shutil.copyfile(new_file, copy / 'embedded.mobileprovision')
    ent = folder / 'rights.plist'
    ent.write_bytes(plistlib.dumps(rights(app)))
    run(SIGN, '--force', '--sign', identity(p), '--timestamp=none', '--entitlements', ent,
        '--generate-entitlement-der', copy, error='Signing failed. Check your Apple Account in Xcode.')
    verify(copy)
    require(resources(copy) == cfg['files'] and rights(copy) == rights(app)
            and digest(copy / 'embedded.mobileprovision') == digest(new_file),
            'The staged app changed unexpectedly.')
    return copy, expiry(p)


def devices(*args, timeout=25):
    with tempfile.TemporaryDirectory(dir=ROOT) as tmp:
        out = Path(tmp) / 'device.json'
        run(XCRUN, 'devicectl', *args, '--quiet', '--timeout', str(timeout),
            '--json-output', out, timeout=timeout + 12, error=WAIT)
        return json.loads(out.read_bytes())['result']


def televisions():
    rows = devices('list', 'devices')['devices']
    return [(r['deviceProperties']['name'], r['hardwareProperties']['udid']) for r in rows
            if r.get('hardwareProperties', {}).get('platform') == 'tvOS'
            and r.get('connectionProperties', {}).get('pairingState') == 'paired']


def location(url):
    require(isinstance(url, str) and url.rstrip('/').endswith('/Luma.app'), STALE)
    return hashlib.sha256(url.rstrip('/').encode()).hexdigest()


def installed(cfg):
    rows = devices('device', 'info', 'apps', '--device', cfg['udid'])['apps']
    found = [a for a in rows if a.get('bundleIdentifier') == cfg['bundle']]
    require(len(found) == 1 and found[0].get('builtByDeveloper') is True and
            str(found[0].get('bundleVersion')) == cfg['build'], STALE)
    return location(found[0].get('url'))


def idle(cfg):
    rows = devices('device', 'info', 'processes', '--device', cfg['udid'])['runningProcesses']
    require(rows and all(isinstance(r.get('executable'), str) and r['executable'] for r in rows),
            'Unable to check running apps. Will retry.')
    require(not any(Path(r['executable']).name == 'Luma' for r in rows),
            'Waiting for Luma to close. A suspended app can still count as running.')


# A disposable, script-free tvOS project asks Xcode for a profile for the existing
# app identifier. No shell phases, network dependencies or user checkout are run.
# Only its Apple-issued profile is used. Its executable is never installed.
def signing_project(folder, cfg):
    project = folder / 'Request.xcodeproj'
    project.mkdir()
    (folder / 'main.c').write_text('int main(void) {return 0;}\n')
    settings = dict(ALWAYS_SEARCH_USER_PATHS='NO', SDKROOT='appletvos', SUPPORTED_PLATFORMS='appletvos', ARCHS='arm64',
                    PRODUCT_NAME='Request', PRODUCT_BUNDLE_IDENTIFIER=cfg['bundle'],
                    DEVELOPMENT_TEAM=cfg['team'], CODE_SIGN_STYLE='Automatic',
                    TVOS_DEPLOYMENT_TARGET='18.0', GENERATE_INFOPLIST_FILE='YES',
                    CURRENT_PROJECT_VERSION='1', MARKETING_VERSION='1.0', TARGETED_DEVICE_FAMILY='3')
    ids = ['%024X' % i for i in range(1, 12)]
    root, group, source, product, target, phase, build, project_list, project_cfg, target_list, target_cfg = ids
    objects = {
        root: dict(isa='PBXProject', mainGroup=group, targets=[target], projectDirPath='',
                   compatibilityVersion='Xcode 14.0', buildConfigurationList=project_list),
        group: dict(isa='PBXGroup', children=[source, product], sourceTree='<group>'),
        source: dict(isa='PBXFileReference', path='main.c', lastKnownFileType='sourcecode.c.c',
                     sourceTree='<group>'),
        product: dict(isa='PBXFileReference', path='Request.app', explicitFileType='wrapper.application',
                      sourceTree='BUILT_PRODUCTS_DIR'),
        target: dict(isa='PBXNativeTarget', name='Request', productName='Request', productReference=product,
                     buildConfigurationList=target_list, buildPhases=[phase], buildRules=[], dependencies=[],
                     productType='com.apple.product-type.application'),
        phase: dict(isa='PBXSourcesBuildPhase', files=[build], buildActionMask='2147483647',
                    runOnlyForDeploymentPostprocessing='0'),
        build: dict(isa='PBXBuildFile', fileRef=source),
        project_cfg: dict(isa='XCBuildConfiguration', name='Debug', buildSettings={}),
        target_cfg: dict(isa='XCBuildConfiguration', name='Debug', buildSettings=settings),
    }
    for key, value in [(project_list, project_cfg), (target_list, target_cfg)]:
        objects[key] = dict(isa='XCConfigurationList', buildConfigurations=[value],
                            defaultConfigurationName='Debug', defaultConfigurationIsVisible='0')
    (project / 'project.pbxproj').write_bytes(plistlib.dumps(
        dict(archiveVersion='1', objectVersion='56', objects=objects, rootObject=root, classes={})))
    return project


def request(folder, cfg):
    project = signing_project(folder, cfg)
    run(XCRUN, 'xcodebuild', '-project', project, '-target', 'Request', '-configuration', 'Debug',
        '-sdk', 'appletvos', '-skipPackageUpdates', '-allowProvisioningUpdates',
        'SYMROOT=' + str(folder / 'Product'), 'OBJROOT=' + str(folder / 'Derived'),
        'SHARED_PRECOMPS_DIR=' + str(folder / 'Pch'), 'COMPILER_INDEX_STORE_ENABLE=NO', 'build',
        cwd=folder, timeout=300, error='Xcode could not refresh signing. Check Apple Accounts and internet access.')
    product = folder / 'Product/Debug-appletvos/Request.app'
    verify(product)
    return product / 'embedded.mobileprovision'


def confirm(cfg):
    # A successful command alone is insufficient. Match the receipt to a fresh
    # device query. Never retry blindly after an interrupted install.
    pending = cfg['pending']
    current = installed(cfg)
    expected = pending.get('expected')
    if not expected:
        require(current == cfg['location'], STALE)
        del cfg['pending']
        return 'No confirmed replacement. Will check again.'
    require(expected != cfg['location'] and current == expected, STALE)
    cfg.update(location=current, expires=pending['expires'], renewed=pending['started'])
    del cfg['pending']
    return 'Renewed and verified on the Apple TV.'


def refresh(cfg, now):
    if 'pending' in cfg:
        return confirm(cfg)
    if cfg['expires'] - now > 3 * DAY:
        return 'Profile valid. Renewal starts in the last three days.'
    require(installed(cfg) == cfg['location'], STALE)
    idle(cfg)
    frozen = ROOT / cfg['snapshot'] / 'Luma.app'
    pinned = examine(frozen, cfg['udid'])
    require(all(pinned[k] == cfg[k] for k in pinned if k != 'expires'), STALE)
    minimum = max(cfg['expires'], now + DAY)
    cached = frozen.parent / 'new.mobileprovision'
    with tempfile.TemporaryDirectory(dir=ROOT) as tmp:
        folder = Path(tmp)
        if not cached.exists() or expiry(profile(cached)) <= minimum:
            delay = 3600 if cfg['expires'] - now < DAY else 6 * 3600
            if 0 <= now - cfg.get('attempt', 0) < delay:
                return cfg.get('status', 'Waiting for Xcode to retry.')
            cfg['attempt'] = now
            candidate = request(folder, cfg)
            incoming = profile(candidate)
            check_profile(incoming, cfg)
            require(expiry(incoming) > minimum, 'Apple has not extended the profile yet. Will retry.')
            write(cached, candidate.read_bytes())
        copy, expires = stage(frozen, folder, cached, cfg, minimum)
        require(installed(cfg) == cfg['location'], STALE)
        idle(cfg)
        cfg['pending'] = dict(started=now, expires=expires)
        save(cfg)
        result = devices('device', 'install', 'app', '--device', cfg['udid'], copy, timeout=90)
        rows = result.get('installedApplications', [])
        require(len(rows) == 1 and isinstance(rows[0], dict), 'Missing install receipt.')
        row = rows[0]
        names = [row[k] for k in ('bundleID', 'bundleIdentifier') if k in row]
        require(names and all(k == cfg['bundle'] for k in names), 'Unexpected installation receipt.')
        cfg['pending']['expected'] = (location(row['installationURL']) if 'installationURL' in row
                                      else installed(cfg))
        save(cfg)
        return confirm(cfg)


def schedule():
    return dict(Label=LABEL, ProgramArguments=['/usr/bin/python3', '-IB', str(WORKER), '--scheduled'],
                StartInterval=3600, RunAtLoad=True, LimitLoadToSessionType='Aqua',
                ProcessType='Background', StandardOutPath='/dev/null', StandardErrorPath='/dev/null')


def loaded():
    return subprocess.run(['/bin/launchctl', 'print', DOMAIN + '/' + LABEL], timeout=10,
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0


def ours():
    if not AGENT.exists() and not AGENT.is_symlink():
        return False
    require(not AGENT.is_symlink() and plistlib.loads(AGENT.read_bytes()) == schedule(),
            'A different schedule already uses that name. Left it alone.')
    return True


def start():
    AGENT.parent.mkdir(parents=True, exist_ok=True)
    if not ours():
        require(not loaded(), 'A different job already uses this name.')
        write(AGENT, plistlib.dumps(schedule()))
    if not loaded():
        run('/bin/launchctl', 'bootstrap', DOMAIN, AGENT,
            error='Could not load the schedule. Check Login Items in System Settings and enable again.')
    require(loaded(), 'Schedule is not loaded. Check Login Items and enable again.')


def remove_snapshot(cfg):
    name = cfg.get('snapshot', '')
    if re.fullmatch('saved-[a-f0-9]{32}', name):
        folder = ROOT / name
        if folder.is_dir() and not folder.is_symlink():
            shutil.rmtree(folder)


def disable():
    if ours():
        if loaded():
            run('/bin/launchctl', 'bootout', DOMAIN + '/' + LABEL,
                error='Could not stop the job. Try again when the current check finishes.')
        AGENT.unlink()
    require(not loaded(), 'The job is still loaded. Try again later.')
    if STATE.exists():
        remove_snapshot(json.loads(STATE.read_bytes()))
        STATE.unlink()
    WORKER.unlink(missing_ok=True)
    print('Disabled. Luma on the TV and the Xcode project are unchanged.')


def choose(items, description, label):
    require(items, 'No paired Apple TV found. Pair it in Xcode, then try again.')
    print(description)
    for n, item in enumerate(items, 1):
        print(' ', n, ''.join(c for c in label(item) if c.isprintable()))
    answer = input('Number (Return to cancel) > ').strip()
    require(answer.isdecimal() and 1 <= int(answer) <= len(items), 'Cancelled.')
    return items[int(answer) - 1]


def choose_app(udid):
    base = Path.home() / 'Library/Developer/Xcode/DerivedData'
    candidates = []
    for path in base.glob('Luma-*/Build/Products/Debug-appletvos/Luma.app'):
        try:
            cfg = examine(path, udid)
            if cfg['expires'] > time.time():
                candidates.append((path, cfg))
        except (Hold, ValueError, OSError, KeyError, plistlib.InvalidFileException):
            continue
    if len(candidates) == 1:
        return candidates[0]
    if candidates:
        return choose(candidates, 'Which signed copy did you just install?',
                      lambda item: 'Build ' + item[1]['build'] + '  ' + str(item[0]))
    print('In Xcode, find Products > Luma.app and choose Show in Finder.')
    values = shlex.split(input('Drag the signed Luma.app here and press Return > '))
    require(len(values) == 1, 'Cancelled. Run Luma from Xcode first.')
    path = Path(values[0]).expanduser()
    return path, examine(path, udid)


def local_time(t):
    return time.strftime('%d %b %Y %H:%M %Z', time.localtime(t))


def enable():
    print('Run the app from Xcode first. Keep the TV reachable. No installation during setup.')
    name, udid = choose(televisions(), 'Choose your Apple TV', lambda x: x[0] + '  …' + x[1][-4:])
    app, cfg = choose_app(udid)
    cfg.update(location=installed(cfg), name=name, snapshot='saved-' + uuid.uuid4().hex)
    require(cfg['expires'] > time.time(), 'Use Run in Xcode once before enabling.')
    print('TV:', name, '  Luma build:', cfg['build'], '  Team:', cfg['team'])
    print('Using:', app, '\nCurrent expiry:', local_time(cfg['expires']))
    print('This Mac will save a private copy, check hourly while logged in and use Xcode')
    print('to renew that build in place when Luma is closed. One TV per Mac login.')
    print('Enabling again replaces your previous selection. No app is removed from the TV.')
    require(input('Type YES to enable > ').strip() == 'YES', 'Cancelled.')
    prior = json.loads(STATE.read_bytes()) if STATE.exists() else {}
    prior_worker = WORKER.read_bytes() if WORKER.is_file() else None
    had_agent = ours()
    require(had_agent or not loaded(), 'Another job uses this name.')
    snapshot = ROOT / cfg['snapshot']
    snapshot.mkdir(mode=0o700)
    try:
        frozen = snapshot / 'Luma.app'
        shutil.copytree(app, frozen, symlinks=True)
        require(all(cfg[k] == v for k, v in examine(frozen, udid).items()), 'Build changed during setup.')
        with tempfile.TemporaryDirectory(dir=ROOT) as tmp:
            stage(frozen, Path(tmp), frozen / 'embedded.mobileprovision', cfg, int(time.time()))
        require(installed(cfg) == cfg['location'], STALE)
        worker = Path(__file__).read_bytes()
        write(WORKER, worker)
        cfg.update(worker=digest(WORKER), enabled=int(time.time()), status='Set up. Waiting for the first scheduled check.')
        save(cfg)
        start()
    except (Exception, KeyboardInterrupt):
        if prior:
            save(prior)
        else:
            STATE.unlink(missing_ok=True)
        if prior_worker is None:
            WORKER.unlink(missing_ok=True)
        else:
            write(WORKER, prior_worker)
        remove_snapshot(cfg)
        if not had_agent and ours() and not loaded():
            AGENT.unlink()
        raise
    remove_snapshot(prior)
    print('Automatic checks enabled. Open this menu again for status or to disable.')


def status():
    if not STATE.is_file():
        print('No saved Apple TV. Use Enable after Run in Xcode.')
        return
    cfg = json.loads(STATE.read_bytes())
    print(cfg['name'], '  Build', cfg['build'])
    print('Schedule:', 'loaded' if ours() and loaded() else 'not loaded. Enable again.')
    print('Recorded expiry:', local_time(cfg['expires']))
    for key, label in [('checked', 'Last check'), ('renewed', 'Last confirmed renewal')]:
        if key in cfg:
            print(label + ':', local_time(cfg[key]))
    print(cfg['status'])
    if time.time() - cfg.get('checked', cfg.get('enabled', 0)) > 2 * 3600:
        print('No recent check. If this Mac has been awake, use Enable again.')


def check():
    require(ours() and STATE.is_file(), 'Use Enable first.')
    cfg = json.loads(STATE.read_bytes())
    require(WORKER.is_file() and not WORKER.is_symlink() and
            cfg['worker'] == digest(WORKER) == digest(Path(__file__)),
            'Helper changed. Use Enable again to approve the update.')
    require(re.fullmatch('saved-[a-f0-9]{32}', cfg['snapshot']), STALE)
    now = int(time.time())
    try:
        result = refresh(cfg, now)
    except Hold as exc:
        result = str(exc)
    except Exception:
        result = 'Check could not finish. Check Xcode and pairing, then retry.'
    cfg.update(checked=now, status=result)
    save(cfg)
    print(result)


def main():
    os.umask(0o077)
    os.environ['PATH'] = '/usr/bin:/bin:/usr/sbin:/sbin'
    require(sys.platform == 'darwin' and os.geteuid() != 0, 'Run as your normal Mac user.')
    # Finder and launchd may inherit the command line tools selection.
    standard = Path('/Applications/Xcode.app/Contents/Developer')
    if 'DEVELOPER_DIR' not in os.environ and standard.is_dir():
        selected = subprocess.run(['/usr/bin/xcode-select', '-p'], stdout=subprocess.PIPE,
                                  stderr=subprocess.DEVNULL, timeout=10)
        if selected.returncode or b'/CommandLineTools' in selected.stdout:
            os.environ['DEVELOPER_DIR'] = str(standard)
    require(sys.argv[1:] in ([], ['--scheduled']), 'Open Renew Luma.command on your Mac.')
    ROOT.mkdir(mode=0o700, parents=True, exist_ok=True)
    require(not ROOT.is_symlink() and ROOT.stat().st_uid == os.getuid() and not ROOT.stat().st_mode & 0o077,
            'Use a private Luma Renewal directory owned by your Mac user.')
    if sys.argv[1:]:
        action = 'check'
    else:
        print('Luma renewal\n1  Enable or update\n2  Status\n3  Check now (may renew if due)\n4  Disable')
        action = input('Choose a number, or Return to cancel > ').strip()
    with (ROOT / 'check.lock').open('a') as lock:
        try:
            # A newly bootstrapped job may be starting alongside the setup menu.
            fcntl.flock(lock, fcntl.LOCK_EX if action == 'check' else fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise Hold('A check or setup is already running. Try again shortly.')
        if action == '1':
            enable()
        elif action == '2':
            status()
        elif action in ('3', 'check'):
            check()
        elif action == '4':
            if input('Type YES to remove this schedule and its local copies > ').strip() == 'YES':
                disable()
        else:
            print('Cancelled.')


if __name__ == '__main__':
    try:
        main()
    except (EOFError, KeyboardInterrupt):
        print('Cancelled.')
    except Hold as exc:
        print(exc)
        sys.exit(1)
    except Exception:
        print('Unable to finish. Check Xcode, file permissions and your network. No passwords needed here.')
        sys.exit(1)
