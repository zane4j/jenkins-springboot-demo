"""Offline unit tests, no Docker or root required."""
import copy
import importlib.machinery
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

HERE = Path(__file__).resolve().parent
loader = importlib.machinery.SourceFileLoader('delivery', str(HERE / 'jenkins-deploy'))
spec = importlib.util.spec_from_loader(loader.name, loader)
d = importlib.util.module_from_spec(spec)
loader.exec_module(d)

class FakeDocker:
    def __init__(self):
        self.current = None
        self.health_results = []
        self.calls = []
    def inspect(self, kind, value, missing=False):
        if kind == 'image':
            return {'Id': 'id-'+value, 'Config': {'Env': ['PATH=/bin'], 'Cmd': ['run']}}
        return self.current
    def call(self,args,capture=False):
        self.calls.append(args)
        return d.names(self.cfg) if args[0]=='ps' and self.current else ''
    def compose(self,cfg,image,state,args):
        self.cfg = cfg
        self.calls.append(args)
        if args[0]=='up':
            self.current = {'Config': {'Image':image, 'Labels':{'com.docker.compose.project':d.names(cfg),'com.docker.compose.service':'app'},'Env':['PATH=/bin']+[k+'='+v for k,v in cfg['env'].items()], 'Cmd':['run']},'Image':'id-'+image,'HostConfig':{'PortBindings':{str(cfg['container_port'])+'/tcp':[{'HostIp':'127.0.0.1','HostPort':str(cfg['host_port'])}]},'Memory':cfg['memory_mb']*1024*1024,'RestartPolicy':{'Name':'always'}}}
        elif args[0]=='rm':
            self.current = None
    def health(self,name):
        return self.health_results.pop(0) if self.health_results else True

class TestDeploy(unittest.TestCase):
    def setUp(self):
        self.cfg = json.loads((HERE/'configs/zane4j-website-prod.json').read_text())
    def test_examples(self):
        for file in (HERE/'configs').glob('*.json'):
            cfg = json.loads(file.read_text())
            self.assertEqual(cfg,d.validate(cfg,cfg['app'],cfg['environment']))
            svc = d.compose_data(cfg,d.ref(cfg,'20261219-120000'))['services']['app']
            self.assertEqual(svc['restart'],'always')
            self.assertTrue(svc['ports'][0].startswith('127.0.0.1:'))
            self.assertNotIn('volumes',svc)
    def test_rejects_unsafe(self):
        for data in [{'privileged':True},{'host_port':22},{'health_paths':['/;id']},{'env':{'TOKEN':'abc'}},{'env':{'APP':'${HOME}'}},{'host_port':True}]:
            cfg = dict(self.cfg, **data)
            with self.assertRaises(ValueError):
                d.validate(cfg,self.cfg['app'],'PROD')
        with self.assertRaises(ValueError):
            d.ref(self.cfg,'../evil')
        with self.assertRaises(ValueError):
            json.loads('{"a":1,"a":2}',object_pairs_hook=d.unique_object)
    def test_update_and_rollback(self):
        docker = FakeDocker()
        docker.cfg = self.cfg
        with tempfile.TemporaryDirectory() as state:
            d.rollout(docker,self.cfg,'20261219-120000',state)
            old = docker.current['Config']['Image']
            changed = dict(self.cfg,memory_mb=256)
            docker.health_results = [False, True]
            with self.assertRaises(ValueError):
                d.rollout(docker,changed,'20261219-120001',state)
            self.assertEqual(old,docker.current['Config']['Image'])
            self.assertEqual(self.cfg['memory_mb']*1024*1024,docker.current['HostConfig']['Memory'])
            d.rollout(docker,changed,'20261219-120002',state)
            self.assertEqual(changed['memory_mb']*1024*1024,docker.current['HostConfig']['Memory'])
    def test_first_failure_removes(self):
        docker = FakeDocker()
        docker.cfg=self.cfg
        docker.health_results=[False]
        with tempfile.TemporaryDirectory() as state:
            with self.assertRaises(ValueError):
                d.rollout(docker,self.cfg,'20261219-120000',state)
            self.assertIsNone(docker.current)
    def test_adopt_refuse_different_port(self):
        docker=FakeDocker()
        docker.cfg=self.cfg
        docker.compose(self.cfg,d.ref(self.cfg,'20261219-120000'),'', ['up'])
        with tempfile.TemporaryDirectory() as state:
            with self.assertRaises(ValueError):
                d.rollout(docker,dict(self.cfg,host_port=18099),'20261219-120001',state)

if __name__ == '__main__':
    unittest.main()
