"""Private, offline renewal tests. No real device, agent, Apple ID or profile is used."""
import importlib.util
import json
from pathlib import Path
import plistlib
import subprocess
import tempfile
import unittest
from unittest.mock import patch

root = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('renewal', root / 'Scripts/renew_luma.py')
job = importlib.util.module_from_spec(spec)
spec.loader.exec_module(job)


class Renewal(unittest.TestCase):
    def replace(self, name, value):
        p = patch.object(job, name, value)
        p.start()
        self.addCleanup(p.stop)

    def setUp(self):
        sandbox = tempfile.TemporaryDirectory()
        self.addCleanup(sandbox.cleanup)
        self.folder = Path(sandbox.name) / 'Test Mac'
        self.folder.mkdir(mode=0o700)
        self.now = 1800000000
        self.team = 'TEST000000'
        self.bundle = 'app.lumaplayer.tv.t' + self.team
        self.url = 'file:///device/old/Luma.app'
        self.path = self.folder / 'Luma.app'
        self.path.mkdir()
        self.address = 'file:///device/new/Luma.app'
        self.version = '67'
        self.installs = 0
        self.asks = 0
        self.loaded = False
        self.reads = 0
        self.fail_after_install = False
        self.running = False
        self.expiry = self.now + job.DAY
        self.valid_until = self.now + 7 * job.DAY
        self.receipt = {'bundleID': self.bundle, 'installationURL': self.address}
        self.rights = {'application-identifier': self.team + '.' + self.bundle, 'get-task-allow': True,
                       'com.apple.developer.team-identifier': self.team}
        (self.path / 'Luma').write_bytes(b'demo')
        (self.path / 'embedded.mobileprovision').write_bytes(b'first')
        (self.path / 'Info.plist').write_bytes(plistlib.dumps(dict(
            CFBundleExecutable='Luma', CFBundleDisplayName='Luma', CFBundleIdentifier=self.bundle,
            CFBundleVersion=self.version, CFBundleSupportedPlatforms=['AppleTVOS'])))
        for key, val in dict(ROOT=self.folder, WORKER=self.folder/'check.py', STATE=self.folder/'state.json',
                             AGENT=self.folder/'jobs'/('renew.plist'), run=self.command, devices=self.devices,
                             verify=lambda app: None, profile=self.profile, rights=lambda app: self.rights,
                             identity=lambda p: 'test', loaded=lambda: self.loaded, request=self.request).items():
            self.replace(key, val)
        self.cfg = job.examine(self.path, 'tv')
        self.cfg.update(snapshot='saved-'+'a'*32, location=job.location(self.url))
        saved = job.ROOT / self.cfg['snapshot']
        saved.mkdir()
        job.shutil.copytree(self.path, saved/'Luma.app')

    def command(self, *args, **kw):
        if args[:2] == (job.SIGN, '--force'):
            return b''
        if args[0] == '/bin/launchctl':
            self.assertIn(args[1], ['bootstrap', 'bootout'])
            self.loaded = args[1] == 'bootstrap'
            return b''
        self.fail('Unexpected command')

    def profile(self, f):
        when = self.expiry if f.read_bytes() == b'first' else self.valid_until
        return dict(Entitlements=self.rights, Platform=['tvOS'], TeamIdentifier=[self.team],
                    DeveloperCertificates=[b'cert'], ProvisionedDevices=['tv'],
                    ExpirationDate=job.dt.datetime.utcfromtimestamp(when))

    def devices(self, *args, **kw):
        self.assertEqual(args[3:5], ('--device', 'tv'))
        if args[1:3] == ('info', 'apps'):
            if self.installs and self.fail_after_install:
                raise job.Hold('disconnected')
            return dict(apps=[dict(bundleIdentifier=self.bundle, builtByDeveloper=True,
                                   bundleVersion=self.version, url=self.url)])
        if args[1:3] == ('info', 'processes'):
            self.reads += 1
            return dict(runningProcesses=[dict(executable='/app/Luma' if self.running else '/Home')])
        self.assertEqual(args[1:3], ('install', 'app'))
        self.assertEqual(args[5].name, 'Luma.app')
        self.assertEqual((args[5]/'Luma').read_bytes(), b'demo')
        self.assertEqual((args[5]/'embedded.mobileprovision').read_bytes(), b'new')
        self.assertNotEqual(self.cfg['location'], job.location(self.address))
        self.installs += 1
        self.url = self.address
        return dict(installedApplications=[self.receipt])

    def request(self, folder, cfg):
        self.asks += 1
        f = folder / 'profile'
        f.write_bytes(b'new')
        return f

    def run_check(self):
        return job.refresh(self.cfg, self.now)

    def test_not_due_no_contact(self):
        self.cfg['expires'] = self.now + 4 * job.DAY
        self.replace('devices', self.fail)
        self.assertIn('valid', self.run_check())
        self.assertEqual(self.asks, 0)

    def test_renew_and_no_second_install(self):
        self.assertIn('verified', self.run_check())
        self.assertEqual(self.cfg['expires'], self.valid_until)
        self.assertEqual(self.reads, 2)
        self.run_check()
        self.assertEqual(self.installs, 1)
        self.assertEqual(self.asks, 1)

    def test_apple_returns_same_date(self):
        self.valid_until = self.expiry
        with self.assertRaisesRegex(job.Hold, 'not extended'):
            self.run_check()
        self.run_check()
        self.assertEqual(self.asks, 1)
        self.assertEqual(self.installs, 0)
        self.now += 7 * 3600
        self.valid_until += 6 * job.DAY
        self.assertIn('verified', self.run_check())

    def test_expired_can_recover(self):
        self.cfg['expires'] = self.now - 1
        self.assertIn('verified', self.run_check())

    def test_busy_and_missing(self):
        self.running = True
        with self.assertRaisesRegex(job.Hold, 'close'):
            self.run_check()
        for bad in ([], [{}], [dict(executable='')], [dict(executable='Luma')]):
            with patch.object(job, 'devices', return_value=dict(runningProcesses=bad)):
                with self.assertRaises(job.Hold):
                    job.idle(self.cfg)
        self.assertEqual((self.asks, self.installs), (0, 0))

    def test_became_busy_late(self):
        def race(*args):
            self.running = True
            return self.request(*args)
        self.replace('request', race)
        with self.assertRaisesRegex(job.Hold, 'close'):
            self.run_check()
        self.assertEqual(self.installs, 0)
        self.running = False
        self.assertIn('verified', self.run_check())
        self.assertEqual(self.asks, 1)

    def test_new_build_or_same_version_reinstall(self):
        self.version = '68'
        with self.assertRaises(job.Hold):
            self.run_check()
        self.version = '67'
        self.url = 'file:///changed/Luma.app/'
        with self.assertRaises(job.Hold):
            self.run_check()
        self.assertEqual(self.installs, 0)

    def test_changed_while_signing(self):
        def race(*args):
            self.version = '68'
            return self.request(*args)
        self.replace('request', race)
        with self.assertRaises(job.Hold):
            self.run_check()
        self.assertEqual(self.installs, 0)

    def test_wrong_target(self):
        for delta in [dict(ProvisionedDevices=['other']), dict(TeamIdentifier=['other']),
                      dict(Platform=['iOS']), dict(Entitlements={}), dict(DeveloperCertificates=[]),
                      dict(Entitlements=dict(self.rights, **{'application-identifier': 'test.other'}))]:
            p = self.profile(self.path / 'embedded.mobileprovision')
            with self.assertRaises(job.Hold):
                job.check_profile(dict(p, **delta), self.cfg)

    def test_offline(self):
        self.replace('devices', lambda *a: job.require(False, 'offline'))
        with self.assertRaisesRegex(job.Hold, 'offline'):
            self.run_check()
        self.assertEqual((self.asks, self.installs), (0, 0))

    def test_edited_snapshot(self):
        (self.folder/self.cfg['snapshot']/'Luma.app/Luma').write_bytes(b'updated')
        with self.assertRaises(job.Hold):
            self.run_check()
        self.assertEqual((self.asks, self.installs), (0, 0))

    def test_recovery_after_disconnect(self):
        self.fail_after_install = True
        with self.assertRaisesRegex(job.Hold, 'disconnected'):
            self.run_check()
        self.cfg = json.loads(job.STATE.read_bytes())
        self.assertIn('pending', self.cfg)
        self.fail_after_install = False
        self.assertIn('verified', self.run_check())
        self.assertEqual(self.installs, 1)

    def test_mismatched_receipt(self):
        self.receipt['bundleID'] = 'another.app'
        with self.assertRaises(job.Hold):
            self.run_check()
        with self.assertRaises(job.Hold):
            self.run_check()
        self.assertEqual(self.installs, 1)
        self.assertEqual(self.cfg['expires'], self.expiry)

    def test_legacy_receipt(self):
        self.receipt = {'bundleIdentifier': self.bundle}
        self.assertIn('verified', self.run_check())

    def test_unrelated_schedule(self):
        job.AGENT.parent.mkdir()
        job.AGENT.write_bytes(plistlib.dumps(dict(Label='other')))
        for proc in [job.start, job.disable]:
            with self.assertRaises(job.Hold):
                proc()
        self.assertEqual(plistlib.loads(job.AGENT.read_bytes())['Label'], 'other')

    def test_enable_reload_check_disable(self):
        self.expiry = int(job.time.time()) + 7 * job.DAY
        self.replace('televisions', lambda: [('Test TV', 'tv')])
        self.replace('choose_app', lambda udid: (self.path, job.examine(self.path, udid)))
        with patch('builtins.input', side_effect=['1', 'YES']), patch('builtins.print'):
            job.enable()
        self.assertTrue(self.loaded)
        schedule = plistlib.loads(job.AGENT.read_bytes())
        self.assertTrue(schedule['RunAtLoad'])
        self.assertEqual(schedule['StartInterval'], 3600)
        self.assertEqual(schedule['ProgramArguments'], ['/usr/bin/python3','-IB',str(job.WORKER),'--scheduled'])
        self.assertEqual(job.WORKER.read_bytes(), Path(job.__file__).read_bytes())
        with patch('builtins.print'):
            job.check()
            job.status()
            job.disable()
        self.assertFalse(any(f.exists() for f in (job.AGENT, job.STATE, job.WORKER)))
        self.assertFalse(self.loaded)
        self.assertEqual(self.installs, 0)

    def test_approve_updates_and_check_worker(self):
        self.expiry = int(job.time.time()) + 7 * job.DAY
        self.version = str(json.loads((root/'Updates.json').read_bytes())['build'])
        p = self.path/'Info.plist'
        p.write_bytes(plistlib.dumps(dict(plistlib.loads(p.read_bytes()),CFBundleVersion=self.version)))
        self.replace('televisions', lambda: [('Test TV', 'tv')])
        self.replace('choose_app', lambda udid: (self.path, job.examine(self.path, udid)))
        with patch('builtins.input', side_effect=['1','YES']), patch('builtins.print'):
            job.enable(True)
        cfg = json.loads(job.STATE.read_bytes())
        self.assertEqual(plistlib.loads(job.AGENT.read_bytes())['StartInterval'],60)
        snapshot = job.ROOT/cfg['snapshot']
        updater = job.update_module(cfg)
        self.assertEqual(updater.recipe(snapshot/'kit'), cfg['recipe'])
        self.assertEqual(cfg['recipe'],json.loads((root/'Updates.json').read_bytes())['recipe'])
        (snapshot/'update_luma.py').write_text('changed')
        with self.assertRaises(job.Hold):
            job.check_update(cfg)
        with patch('builtins.print'):
            job.disable()
        self.assertFalse(snapshot.exists())
        self.assertEqual(self.installs,0)

    def test_xcode_team_rewrite(self):
        import runpy
        from types import SimpleNamespace
        updater = SimpleNamespace(**runpy.run_path(str(root/'Scripts/update_luma.py')))
        project = updater.PROJECT
        original = updater.local(root,project)
        version = json.loads((root/'Updates.json').read_bytes())['build']
        edited = self.folder/'Xcode'
        updater.prepare(root,edited)
        (edited/'Updates.json').write_bytes((root/'Updates.json').read_bytes())
        changed = original.replace(b'ProvisioningStyle = "Automatic";',
            b'DevelopmentTeam = TEST000000; ProvisioningStyle = Automatic;')
        changed = changed.replace(b'LUMA_TRAKT_CLIENT_ID = "";',
            b'DEVELOPMENT_TEAM = TEST000000; LUMA_TRAKT_CLIENT_ID = sample;')
        changed = changed.replace(b'app.lumaplayer.tv.t$(DEVELOPMENT_TEAM)',b'app.lumaplayer.tv.tTEST000000.demo')
        changed = updater.VERSION.sub(b'CURRENT_PROJECT_VERSION = '+str(version).encode()+b';',changed)
        (edited/project).write_bytes(changed)
        kit = self.folder/'kit'
        self.assertEqual(job.prepare_updates(updater,edited,kit,str(version),original),updater.recipe(root))
        self.assertEqual((kit/project).read_bytes(),original)
        self.assertEqual((edited/project).read_bytes(),changed)
        (edited/project).write_bytes(changed.replace(b'Scripts/deps.sh',b'Scripts/other.sh'))
        with self.assertRaises(job.Hold):
            job.prepare_updates(updater,edited,self.folder/'unsafe',str(version),original)

    def test_confirm_and_renew_updated_build(self):
        before = job.current_app(self.cfg)
        folder = before.parent/('app-'+'f'*32)
        target = folder/'Luma.app'
        job.shutil.copytree(before,target)
        meta = target/'Info.plist'
        meta.write_bytes(plistlib.dumps(dict(plistlib.loads(meta.read_bytes()),CFBundleVersion='86')))
        candidate = dict(job.examine(target,'tv'), active=folder.name)
        self.cfg['pendingUpdate'] = dict(new=candidate,expected=job.location(self.address))
        with self.assertRaises(job.Hold):
            job.finish_update(self.cfg)
        self.assertTrue(before.exists())
        self.version,self.url='86',self.address
        job.finish_update(self.cfg)
        self.assertEqual(job.current_app(self.cfg),target)
        self.assertFalse(before.exists())
        self.assertNotIn('pendingUpdate',self.cfg)
        self.assertEqual(self.cfg['build'],'86')
        self.address='file:///device/renewed/Luma.app'
        self.receipt['installationURL']=self.address
        self.assertIn('Renewed',job.refresh(self.cfg,self.now))
        self.assertEqual(self.cfg['location'],job.location(self.address))

    def test_cancel(self):
        self.replace('televisions', lambda: [('Test TV', 'tv')])
        with patch('builtins.input', return_value=''), patch('builtins.print'):
            with self.assertRaises(job.Hold):
                job.enable()
        self.assertFalse(job.AGENT.exists())
        self.assertFalse(job.STATE.exists())

    def test_failed_bootstrap_rolls_back(self):
        self.expiry = int(job.time.time()) + 7 * job.DAY
        self.replace('televisions', lambda: [('Test TV', 'tv')])
        self.replace('choose_app', lambda udid: (self.path, job.examine(self.path, udid)))
        self.replace('loaded', lambda: False)
        with patch('builtins.input', side_effect=['1', 'YES']), patch('builtins.print'):
            with self.assertRaisesRegex(job.Hold, 'Schedule is not loaded'):
                job.enable()
        self.assertFalse(any(p.exists() for p in [job.WORKER, job.STATE, job.AGENT]))
        self.assertEqual(self.installs, 0)

    def test_signing_project(self):
        f = job.signing_project(self.folder, self.cfg)
        d = plistlib.loads((f/'project.pbxproj').read_bytes())
        self.assertNotIn('PBXShellScriptBuildPhase', str(d))
        self.assertNotIn('XCRemoteSwiftPackageReference', str(d))
        self.assertIn(self.bundle, str(d))


if __name__ == '__main__':
    unittest.main()
