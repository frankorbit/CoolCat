"""Run against a private, disposable local PHP instance only. Never targets LXI."""
import http.client
import json
import os
import subprocess
import unittest
from types import SimpleNamespace

import uuid

PORT = int(os.environ["XJ_TEST_PORT"])
ORIGIN = f'http://127.0.0.1:{PORT}'

def sql(statement):
    return subprocess.check_output(['mariadb','--no-defaults','--socket='+os.environ['XJ_TEST_SOCKET'],
                                    '-u','root','-N','xiaoju_test','-e',statement],text=True).strip()

class Client:
    cookie = ''
    def call(self, method, path, data=None, headers=None):
        h = dict(headers or {})
        if self.cookie:
            h['Cookie'] = self.cookie
        if data is not None:
            h['Content-Type'] = 'application/json'
        conn = http.client.HTTPConnection('127.0.0.1',PORT,timeout=12)
        conn.request(method,path,json.dumps(data) if data is not None else None,h)
        r = conn.getresponse()
        if r.getheader('Set-Cookie'):
            self.cookie = r.getheader('Set-Cookie').split(';')[0]
        raw = r.read()
        conn.close()
        return SimpleNamespace(status_code=r.status,headers=r.headers,
            json=json.loads(raw) if 'application/json' in r.getheader('Content-Type','') else None)
    def get(self,path):
        return self.call('GET',path)
    def post(self,path,json,headers=None):
        return self.call('POST',path,json,headers)

class HTTPTests(unittest.TestCase):
    def post(self, client, path, data):
        return client.post(path, json=data, headers=self.headers)

    def test_private_messages_unread_dedup(self):
        (a, b, c) = self.clients
        r = self.post(a, '/api/messages/2', {'body': '你好 <script>alert(1)</script>', 'client_id': 'test-message-0001'})
        self.assertEqual(r.status_code, 201)
        mid = r.json['id']
        self.assertEqual(self.post(a, '/api/messages/2', {'body': '你好 <script>alert(1)</script>', 'client_id': 'test-message-0001'}).json['id'], mid)
        self.assertEqual(len(a.get('/api/messages/2').json['messages']), 1)
        self.assertEqual(len(b.get('/api/messages/1').json['messages']), 1)
        self.assertEqual(c.get('/api/messages/1').json['messages'], [])
        self.assertEqual(c.get('/api/messages/2').json['messages'], [])
        self.assertEqual(next((u for u in b.get('/api/users').json['users'] if u['id'] == 1))['unread'], 1)
        self.assertEqual(self.post(b, '/api/read/1', {'last_id': mid}).status_code, 200)
        self.assertEqual(next((u for u in b.get('/api/users').json['users'] if u['id'] == 1))['unread'], 0)
        self.assertEqual(self.post(a, '/api/messages/3', {'body': 'different', 'client_id': 'test-message-0001'}).status_code, 409)

    def test_auth_csrf_validation(self):
        a = self.clients[0]
        anonymous = self.app.test_client()
        self.assertEqual(anonymous.get('/api/users').status_code, 401)
        self.assertEqual(a.post('/api/logout', json={}).status_code, 403)
        self.assertEqual(a.post('/api/logout', json={}, headers={'X-Chat-Request': '1', 'Origin': 'https://evil.example'}).status_code, 403)
        self.assertEqual(self.post(a, '/api/messages/2', {'body': 'x' * 2001, 'client_id': 'message-long'}).status_code, 400)
        self.assertEqual(self.post(a, '/api/messages/999', {'body': 'hi', 'client_id': 'message-unknown'}).status_code, 404)
        self.post(a, '/api/logout', {})
        self.assertEqual(a.get('/api/me').status_code, 401)
        self.assertEqual(self.post(a, '/api/login', {'username': 'testuser0', 'password': 'wrong'}).status_code, 401)
        self.assertEqual(self.post(a, '/api/login', {'username': 'testuser0', 'password': 'Independent-pass123!'}).status_code, 200)

    def test_pages(self):
        c = self.app.test_client()
        self.assertEqual(c.get('/').status_code, 200)
        self.assertEqual(c.get('/static/app.js').status_code, 200)
        self.assertEqual(c.get('/static/style.css').status_code, 200)

    def cat(self, i, path, body):
        return self.clients[i].post('/api/cat/' + path, json=body, headers=dict(self.headers, Authorization='Bearer ' + self.tokens[i]))

    def poll(self, i, **kw):
        body = dict(peer_id='device00' + str(i), name='猫' + str(i), door='open', version=7, enabled=True, after=0)
        body.update(kw)
        r = self.cat(i, 'poll', body)
        self.assertEqual(r.status_code, 200, r.json)
        return r.json

    def accept(self, a=0, b=1):
        self.assertEqual(self.cat(a, 'friends/request', {'username': 'testuser' + str(b)}).status_code, 201)
        self.assertEqual(self.cat(b, 'friends/' + str(a + 1), {'action': 'accept'}).status_code, 200)

    def send(self, i, peer, channel=None, message=None, closing=False):
        return self.cat(i, 'send', dict(peer=peer, channel=channel or str(uuid.uuid4()), message=json.dumps(message) if message is not None else None, closing=closing))

    def test_friend_consent_and_revocation(self):
        ch = str(uuid.uuid4())
        knock = {'knock': {'profile': {'name': '猫'}}}
        self.assertEqual(self.send(0, 2, ch, knock).status_code, 403)
        self.cat(0, 'friends/request', {'username': 'testuser1'})
        self.assertEqual(self.send(0, 2, ch, knock).status_code, 403)
        self.assertEqual(self.cat(0, 'friends/2', {'action': 'accept'}).status_code, 403)
        self.assertEqual(self.cat(2, 'friends/1', {'action': 'accept'}).status_code, 404)
        self.assertEqual(self.cat(1, 'friends/1', {'action': 'accept'}).status_code, 200)
        self.assertEqual(self.send(0, 2, ch, knock).status_code, 200)
        self.assertEqual(self.poll(2)['events'], [])
        events = self.poll(1)['events']
        self.assertEqual(len(events), 1)
        self.assertEqual(events[0]['sender'], 1)
        self.assertEqual(self.poll(1)['events'][0]['id'], events[0]['id'])
        self.assertEqual(self.poll(1, after=events[0]['id'])['events'], [])
        self.assertEqual(self.send(1, 1, ch, {'welcome': {}}).status_code, 200)
        self.assertEqual(self.cat(1, 'friends/1', {'action': 'remove'}).status_code, 200)
        self.assertEqual(self.poll(0)['events'], [])
        self.assertEqual(self.poll(0)['active_channels'], [])
        self.assertEqual(self.send(0, 2, ch, knock).status_code, 403)

    def test_closing_payload_order_and_channel_ownership(self):
        self.accept()
        self.accept(0, 2)
        ch = str(uuid.uuid4())
        self.assertEqual(self.send(0, 2, ch, {'knock': {}}).status_code, 200)
        self.assertEqual(self.send(2, 1, ch, {'enter': {}}).status_code, 403)
        self.assertEqual(self.send(0, 2, ch, {'bye': {}}, True).status_code, 200)
        result = self.poll(1)
        self.assertEqual([json.loads(e['message']) for e in result['events']], [{'knock': {}}, {'bye': {}}])
        self.assertTrue(result['events'][-1]['closing'])
        self.assertIn(ch, result['active_channels'])
        result = self.poll(1, after=result['events'][-1]['id'])
        self.assertNotIn(ch, result['active_channels'])
        self.assertEqual(self.send(0, 2, ch, {'enter': {}}).status_code, 409)

    def test_arena_challenge_relay(self):
        self.accept()
        friend = self.poll(0)['friends'][0]
        self.assertFalse(friend['arena'])
        self.assertIsNone(friend['power'])
        self.assertEqual(self.send(0, 2, None, {'challenge': {'profile': {}, 'from': 'device000'}}).status_code, 409)
        self.poll(0, arena=True, power=42)
        self.assertEqual(self.send(0, 2, None, {'challenge': {'profile': {}, 'from': 'device000'}}).status_code, 409)
        self.poll(1, arena=True, power=7)
        friend = self.poll(0, arena=True, power=42)['friends'][0]
        self.assertTrue(friend['arena'])
        self.assertEqual(friend['power'], 7)
        ch = str(uuid.uuid4())
        self.assertEqual(self.send(0, 2, ch, {'challenge': {'profile': {}, 'from': 'device000'}}).status_code, 200)
        self.assertEqual(self.send(1, 1, ch, {'duel': {'profile': {}, 'seed': 1, 'challengerWins': True, 'injuries': []}}, True).status_code, 200)
        self.assertEqual([list(json.loads(e['message'])) for e in self.poll(1)['events']], [['challenge']])
        result = self.poll(0, arena=True)
        self.assertEqual([list(json.loads(e['message'])) for e in result['events']], [['duel']])
        self.assertTrue(result['events'][0]['closing'])
        self.poll(1, arena=False, power=7)
        self.assertIsNone(self.poll(0, arena=True)['friends'][0]['power'])
        for bad in (dict(arena='1'), dict(arena=True, power=0), dict(arena=True, power=101), dict(arena=True, power='9')):
            r = self.cat(0, 'poll', dict(peer_id='device000', name='猫0', door='open', version=8, enabled=True, after=0, **bad))
            self.assertEqual(r.status_code, 400, bad)
        self.poll(1, arena=True, door='antisocial')
        self.assertEqual(self.send(0, 2, None, {'challenge': {'profile': {}, 'from': 'device000'}}).status_code, 409)

    def test_claw_grab_relay(self):
        self.accept()
        grab = {'grab': {'profile': {}, 'from': 'device000'}}
        self.assertFalse(self.poll(0)['friends'][0]['claw'])
        self.assertEqual(self.send(0, 2, None, grab).status_code, 409)
        self.poll(0, claw=True)
        self.assertEqual(self.send(0, 2, None, grab).status_code, 409)
        self.poll(1, claw=True)
        self.assertTrue(self.poll(0, claw=True)['friends'][0]['claw'])
        self.assertEqual(self.send(0, 2, None, {'grabbed': {'profile': {}}}).status_code, 409)
        ch = str(uuid.uuid4())
        self.assertEqual(self.send(0, 2, ch, grab).status_code, 200)
        self.assertEqual(self.send(1, 1, ch, {'grabbed': {'profile': {}, 'version': 8}}).status_code, 200)
        self.assertEqual(self.send(0, 2, ch, {'fought': {'won': False}}).status_code, 200)
        self.assertEqual(self.send(0, 2, ch, {'bye': {}}, True).status_code, 200)
        self.assertEqual([list(json.loads(e['message'])) for e in self.poll(1, claw=True)['events']], [['grab'], ['fought'], ['bye']])
        self.assertEqual([list(json.loads(e['message'])) for e in self.poll(0, claw=True)['events']], [['grabbed']])
        r = self.cat(0, 'poll', dict(peer_id='device000', name='猫0', door='open', version=8, enabled=True, after=0, claw='1'))
        self.assertEqual(r.status_code, 400)
        self.poll(1, claw=True, door='antisocial')
        self.assertEqual(self.send(0, 2, None, grab).status_code, 409)

    def test_large_letter_limits_and_auth(self):
        self.accept()
        ch = str(uuid.uuid4())
        self.assertEqual(self.send(0, 2, ch, {'knock': {'image': 'a' * 400000}}).status_code, 200)
        self.assertGreater(len(self.poll(1)['events'][0]['message']), 400000)
        self.assertEqual(self.send(0, 2, None, {'knock': {'image': 'a' * 530000}}).status_code, 413)
        self.assertEqual(self.send(0, 2, ch, {'shell': {'command': 'whoami'}}).status_code, 400)
        self.assertEqual(self.post(self.clients[0], '/api/messages/2', {'body': 'a' * 20000}).status_code, 413)
        self.assertEqual(self.post(self.clients[0], '/api/cat/poll', {}).status_code, 401)
        self.assertEqual(self.clients[0].post('/api/cat/poll', json={}, headers=dict(self.headers, Authorization='Bearer ' + self.tokens[0], Origin='https://other.example')).status_code, 403)

    def test_visibility_directory_opt_in_and_persistence(self):
        self.assertEqual(self.poll(0)['visibility'], 'private')
        self.assertEqual(self.poll(0)['directory'], [])
        for i in (0, 1):
            self.assertEqual(self.cat(i, 'visibility', {'visibility': 'public'}).status_code, 200)
        result = self.poll(0)
        self.assertEqual([u['id'] for u in result['directory']], [2])
        self.assertEqual(set(result['directory'][0]), {'id', 'username', 'nickname', 'online'})
        self.assertTrue(result['directory'][0]['online'])
        self.assertEqual(self.poll(2)['directory'], [])
        self.assertEqual(self.send(0, 2, message={'knock': {}}).status_code, 403)
        self.cat(1, 'logout', {})
        result = self.poll(0)['directory']
        self.assertEqual([u['id'] for u in result], [2])
        self.assertFalse(result[0]['online'])
        r = self.post(self.clients[1], '/api/cat/login', {'username': 'testuser1', 'password': 'Independent-pass123!'})
        self.tokens[1] = r.json['token']
        self.assertEqual(self.poll(1)['visibility'], 'public')
        self.assertEqual(self.cat(1, 'visibility', {'visibility': 'private'}).status_code, 200)
        self.assertEqual(self.poll(0)['directory'], [])
        self.assertEqual(self.poll(1)['directory'], [])
        self.assertEqual(self.cat(0, 'visibility', {'visibility': 'invalid'}).status_code, 400)
        self.assertEqual(self.post(self.clients[0], '/api/cat/visibility', {'visibility': 'public'}).status_code, 401)

    def test_private_friends_and_public_unfriend(self):
        self.accept()
        self.assertTrue(self.poll(0)['friends'][0]['online'])
        self.assertEqual(self.poll(0)['directory'], [])
        for i in (0, 1):
            self.cat(i, 'visibility', {'visibility': 'public'})
        ch = str(uuid.uuid4())
        self.assertEqual(self.send(0, 2, ch, {'knock': {}}).status_code, 200)
        self.cat(1, 'visibility', {'visibility': 'private'})
        self.assertEqual(self.send(1, 1, ch, {'welcome': {}}).status_code, 200)
        self.cat(1, 'visibility', {'visibility': 'public'})
        self.assertEqual(self.cat(1, 'friends/1', {'action': 'remove'}).status_code, 200)
        r = self.poll(0)
        self.assertEqual(r['friends'], [])
        self.assertEqual(r['events'], [])
        self.assertEqual([u['id'] for u in r['directory']], [2])
        self.assertEqual(self.send(0, 2, ch, {'enter': {}}).status_code, 403)
        self.accept()
        self.assertTrue(self.poll(0)['friends'][0]['online'])

    def setUp(self):
        self.assertEqual(Client().get('/healthz').json,{'ok':True})
        tables = 'cat_events cat_links cat_devices cat_friends cat_profiles sessions messages chat_reads users rate_limits'
        sql('SET FOREIGN_KEY_CHECKS=0;'+''.join('TRUNCATE '+t+';' for t in tables.split()))
        self.app = SimpleNamespace(test_client=Client)
        self.headers = {'X-Chat-Request':'1','Origin':ORIGIN}
        self.clients = [Client() for _ in range(3)]
        self.tokens = []
        for i,c in enumerate(self.clients):
            creds = dict(username='testuser'+str(i),password='Independent-pass123!')
            r = self.post(c,'/api/register',dict(**creds,nickname='朋友'+str(i),invitation='temporary-test-only'))
            self.assertEqual(r.status_code,200,r.json)
            self.tokens.append(self.post(c,'/api/cat/login',creds).json['token'])
        for i in range(3):
            self.poll(i)

    def test_arena_columns_migrate_old_database(self):
        # The PHP schema is new, so check its defaults instead of a SQLite ALTER.
        self.assertEqual(sql('SELECT arena,power,claw FROM cat_devices WHERE user_id=1'),'0\tNULL\t0')
    def test_password_hash_and_cookie(self):
        import hashlib
        method,salt,digest = sql('SELECT password FROM users WHERE id=1').split('$')
        self.assertEqual(method,'pbkdf2:sha256:600000')
        self.assertEqual(hashlib.pbkdf2_hmac('sha256',b'Independent-pass123!',salt.encode(),600000).hex(),digest)
        r = self.post(Client(),'/api/login',dict(username='testuser0',password='Independent-pass123!'))
        for attr in ('HttpOnly','SameSite=Lax'):
            self.assertIn(attr,r.headers['Set-Cookie'])
    def test_persistence_and_pagination(self):
        sql('INSERT INTO messages(sender,recipient,body,created,client_id) VALUES '+
            ','.join(f"(1,2,'{i}',1700000000,'message-{i}')" for i in range(125)))
        c = self.clients[1]
        first = c.get('/api/messages/1').json
        self.assertTrue(first['has_more'])
        self.assertEqual(len(first['messages']),100)
        self.assertEqual(first['messages'][0]['body'],'25')
        older = c.get('/api/messages/1?before=26').json
        self.assertEqual(len(older['messages']),25)
        self.assertFalse(older['has_more'])
        self.assertEqual(len(c.get('/api/messages/1?after=100').json['messages']),25)
    def test_offline_disabled_relogin(self):
        self.accept()
        self.send(0,2,message={'knock':{}})
        self.poll(1,enabled=False)
        self.assertEqual(self.poll(0)['active_channels'],[])
        self.assertEqual(self.send(0,2,message={'knock':{}}).status_code,409)
        self.poll(1)
        r = self.post(Client(),'/api/cat/login',dict(username='testuser1',password='Independent-pass123!'))
        self.assertEqual(self.cat(1,'poll',{}).status_code,401)
        self.tokens[1] = r.json['token']
        self.assertEqual(self.poll(1)['events'],[])
        self.poll(1,door='antisocial')
        self.assertEqual(self.send(0,2,message={'knock':{}}).status_code,409)
        sql('UPDATE cat_devices SET seen=0 WHERE user_id=2')
        self.assertFalse(self.poll(0)['friends'][0]['online'])

if __name__=='__main__':
    unittest.main(defaultTest='HTTPTests',verbosity=2)
