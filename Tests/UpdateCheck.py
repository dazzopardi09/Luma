"""No TV, Apple account, build or network. Exercise both ends of the approval."""
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
import uuid

repo = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(repo/'Scripts'))
import update_luma as u


class Bridge:
    def __init__(self,request):
        self.request = request
        self.phases = []
        self.ack = True

    def read(self):
        return json.dumps(self.request).encode()

    def send(self, token, phase):
        assert token == self.request['id']
        self.phases.append(phase)
        if phase == 'ready' and self.ack:
            self.request['ready'] = True


class Checks(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.kit = Path(folder.name)/'kit'
        self.pin = u.prepare(repo,self.kit)
        self.manifest = json.loads((repo/'Updates.json').read_bytes())
        self.version = self.manifest['build']
        self.raw = (repo/'Updates.json').read_bytes()
        self.req = dict(id=str(uuid.uuid4()).upper(), time=500, ready=False,
                        build=self.version, digest=u.sha(self.raw), **{'from':self.version-1})
        self.tv = Bridge(self.req)
        self.calls = []
        self.downloads = []
        self.installs = []
        self.stop = None

    def fetch(self,p):
        self.downloads.append(p)
        return self.raw if p=='Updates.json' else u.local(repo,p)

    def compile(self,p):
        self.calls.append('compile')
        if self.stop:
            self.stop()
        return 'unsigned'

    def sign(self,app,build):
        self.assertEqual((app,build),('unsigned',str(self.version)))
        self.calls.append('sign')
        return 'signed'

    def run_job(self,old=None):
        with patch.object(u.time,'sleep'):
            return u.process(self.tv,old or self.version-1,self.kit,self.pin,
                             lambda:self.calls.append('guard'),self.sign,self.installs.append,
                             self.fetch,self.compile,lambda:500)

    def test_exact_release(self):
        self.assertEqual(u.make_manifest(repo,self.manifest['notes']),self.raw)
        self.assertEqual(self.pin,self.manifest['recipe'])

    def test_app_source_delta(self):
        (self.kit/'App/Luma.swift').write_text('prior')
        self.run_job()
        self.assertEqual(self.downloads,['Updates.json','App/Luma.swift'])
        self.assertEqual(self.calls,['guard','compile','sign','guard','guard'])
        self.assertEqual(self.installs,['signed'])
        self.assertEqual(self.tv.phases,['building','signing','ready'])

    def test_current_and_older_never_contact_tv(self):
        self.tv = None
        for old in (self.version,self.version+1):
            self.assertEqual(self.run_job(old),'No newer release.')
        self.assertFalse(self.calls)

    def test_no_untrusted_request(self):
        req = self.req.copy()
        for key,value in [('id','../../invalid'),('from',1),('build',1),('time',480),
                          ('time',530),('digest','wrong'),('ready','false')]:
            self.tv = Bridge(dict(req,**{key:value}))
            self.assertEqual(self.run_job(),'No current TV request.')
        self.assertFalse(self.calls)

    def test_different_release_or_redirected_path(self):
        for bad in ['../escape','App/../../escape','/absolute','App/a.swift?query','Scripts/build.sh']:
            manifest = dict(self.manifest,files={bad:'a'*64})
            with self.assertRaises(u.UpdateError):
                u.parse(json.dumps(manifest).encode())
        self.raw += b' '
        self.run_job()
        self.assertFalse(self.calls)

    def test_corrupt_source(self):
        self.manifest['files']['Core/Player.m']='a'*64
        self.raw=json.dumps(self.manifest).encode()
        self.req['digest']=u.sha(self.raw)
        with self.assertRaises(u.UpdateError):
            self.run_job()
        self.assertEqual(self.calls,['guard'])
        self.assertEqual(self.tv.phases[-1],'failed')

    def test_changed_build_tools(self):
        (self.kit/'build.sh').write_text('exit 1')
        with self.assertRaises(u.Manual):
            self.run_job()
        self.assertEqual(self.tv.phases[-1],'manual')
        self.assertNotIn('compile',self.calls)

    def test_cancelled_while_building(self):
        self.stop=lambda:self.req.update(time=0)
        with self.assertRaises(u.UpdateError):
            self.run_job()
        self.assertNotIn('sign',self.calls)
        self.assertFalse(self.installs)

    def test_no_final_authorisation(self):
        self.tv.ack=False
        with self.assertRaises(u.UpdateError):
            self.run_job()
        self.assertFalse(self.installs)

    def test_changed_device(self):
        def changed():
            raise u.UpdateError('different install')
        with self.assertRaises(u.UpdateError):
            u.process(self.tv,self.version-1,self.kit,self.pin,changed,self.sign,self.installs.append,
                      self.fetch,self.compile,lambda:500)
        self.assertNotIn('compile',self.calls)
        self.assertFalse(self.installs)


if __name__=='__main__':
    unittest.main()
