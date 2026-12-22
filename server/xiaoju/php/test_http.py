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
        combined = b.get('/api/messages/1?users=1').json
        self.assertEqual(len(combined['messages']), 1)
        self.assertEqual(next(u for u in combined['users'] if u['id']==1)['unread'], 1)
        self.assertNotIn('users', b.get('/api/messages/1').json)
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

    def test_account_feed_queue(self):
        self.ready(0)
        sql("UPDATE battle_accounts SET stamina=20 WHERE uid=1")
        feed = dict(event='a'*32,kind='feed')
        duel = dict(event='b'*32,kind='duel',won=False)
        for _ in range(2):
            p = self.ready(0,efforts=[duel,feed])
            self.assertEqual((p['stamina'],p['fedToday'],p['xp']), (15,1,10))
        self.command(0,'grow',source='feed',event=feed['event'])
        # Zero-cooldown events must tolerate clock/DB timestamp skew.
        sql("UPDATE battle_ledger SET ts=ts+2 WHERE uid=1 AND kind='feed'")
        p = self.ready(0,efforts=[dict(event='%032x'%n,kind='feed') for n in range(7)])
        self.assertEqual((p['stamina'],p['fedToday'],p['xp']), (100,8,35))
        sql("UPDATE battle_accounts SET stamina=15 WHERE uid=1")
        extra = dict(event='c'*32,kind='feed')
        for _ in range(2):
            p = self.ready(0,efforts=[extra])
            self.assertEqual((p['stamina'],p['fedToday'],p['xp']), (30,9,35))
        self.assertEqual(self.ready(1)['fedToday'],0)

    def test_account_efforts(self):
        self.accept()
        first = self.ready(0, power=99)
        other = self.ready(1)
        events = [dict(event='%032x'%n, kind=k, won=w)
                  for n,(k,w) in enumerate([('casual',True),('casual',False),('duel',True),('duel',False)])]
        for n, expected in enumerate([90,70,50,20]):
            state = self.ready(0, efforts=events[:n+1], power=99)
            self.assertEqual(state['effortAck'], [e['event'] for e in events[:n+1]])
            self.assertEqual(state['stamina'], expected)
            for field in ('wins','losses','power','xp','fish'):
                self.assertEqual(first[field], state[field])
        self.assertEqual(self.ready(1)['stamina'], other['stamina'])
        friend = self.poll(1, battleVersion=2, arena=True)['friends'][0]
        self.assertEqual((friend['power'], friend['stamina']), (first['power'],20))
        self.assertEqual(sql("SELECT COUNT(*) FROM battle_ledger WHERE kind='effort' AND uid=1"), '4')
        # Even identical IDs belong to distinct accounts.
        self.assertEqual(self.ready(1, efforts=events[:1])['stamina'], 90)
        body = dict(peer_id='device000', name='猫0', door='open', version=7, enabled=True,
                    after=0, battleVersion=2, arena=True)
        for invalid in [dict(events[0],uid=2),dict(events[0],won=1),dict(events[0],kind='ranked'),
                        dict(events[0],cost=-50), dict(events[0],event='bad')]:
            self.assertEqual(self.cat(0,'poll',dict(body,efforts=[invalid])).status_code,400)
        self.assertEqual(self.ready(0, efforts=events)['stamina'],20)
        self.assertEqual(self.ready(0, efforts=[dict(events[-1],event='f'*32)])['stamina'],0)

    def ready(self, i, **kwargs):
        return self.poll(i, battleVersion=2, arena=True, **kwargs)['battle']

    def command(self, i, op, code=200, **data):
        response = self.cat(i, 'battle', dict(op=op, **data))
        self.assertEqual(response.status_code, code, response.json)
        return response.json.get('match', response.json)

    def start_bout(self, key, a=0, b=1):
        return self.command(b,'accept',id=key)

    def test_lottery(self):
        import concurrent.futures
        from pathlib import Path
        root = Path(os.environ['XJ_TEST_SOCKET']).parent/'xiaoju'
        def state(i):
            return self.ready(i, lotteryVersion=1)['lottery']
        self.assertNotIn('lottery',self.ready(0))
        sql("DROP TABLE lottery_tickets,lottery_draws; DELETE FROM xj_locks WHERE id=7")
        day = state(0)['day']
        self.assertEqual(state(1)['previous'],state(0)['previous'])
        state(2)
        buy = dict(action='buy',day=day,event='a'*32,number='007')
        for num in ['',None,7,'00','1000',' 00','-01','００７','007\n']:
            self.command(0,'lottery',400,**dict(buy,number=num))
        self.command(0,'lottery',400,**buy,price=0)
        self.command(0,'lottery',409,**dict(buy,day=day-1))
        sql('UPDATE battle_accounts SET fish=0 WHERE uid=1')
        self.command(0,'lottery',409,**buy)
        self.assertIsNone(state(0)['ticket'])
        sql('UPDATE battle_accounts SET fish=5 WHERE uid=1')
        with concurrent.futures.ThreadPoolExecutor(2) as pool:
            orders = list(pool.map(lambda id:self.cat(0,'battle',dict(buy,op='lottery',event=id*32)), 'ab'))
        self.assertEqual(sorted(r.status_code for r in orders),[200,409])
        buy['event']='ab'[next(i for i,r in enumerate(orders) if r.status_code==200)]*32
        self.assertEqual(self.command(0,'lottery',**buy)['fish'],4)
        self.command(0,'lottery',409,**dict(buy,number='333'))
        self.assertIsNone(state(1)['ticket'])
        for i,num in enumerate(['007','000','999']):
            if i: self.command(i,'lottery',**dict(buy,number=num))
            self.assertEqual(state(i)['ticket'],num)
        self.assertEqual(sql('SELECT SUM(fish) FROM battle_accounts'),'12')
        sql(f"UPDATE lottery_tickets SET day=day-1; UPDATE battle_ledger SET ref={day-1} WHERE kind='lotteryBuy'; "
            f"UPDATE lottery_draws SET number='070' WHERE day={day-1}; UPDATE battle_accounts SET fish_day=fish_day-1")
        for _ in range(2):
            subprocess.run(['php',str(root/'lottery-cron.php')],check=True)
        for i,(hits,prize) in enumerate([(1,2),(2,5),(0,0)]):
            s=state(i)
            self.assertEqual(s['unread'],1)
            self.assertEqual(s['letters'],[dict(day=day-1,number=['007','000','999'][i],draw='070',hits=hits,prize=prize,seen=0)])
            self.assertEqual(self.ready(i)['fish'],5+prize)
        self.command(0,'lottery',**dict(buy,day=day-1))
        self.assertIsNone(state(0)['ticket'])
        self.command(0,'lottery',409,**buy)
        for _ in range(2): self.command(0,'lottery',action='read',day=day-1)
        self.assertEqual(state(0)['unread'],0)
        self.assertEqual(state(1)['unread'],1)
        self.assertEqual(self.ready(0)['fish'],7)
        self.command(0,'lottery',**dict(buy,event='c'*32))
        sql(f"UPDATE lottery_tickets SET day=day-2 WHERE day={day}; INSERT INTO lottery_draws VALUES({day-2},'007',0)")
        self.assertEqual(state(0)['letters'][1]['prize'],20)
        self.assertEqual(self.command(0,'lottery',action='history',before=day-1)['letters'][0]['number'],'007')
        self.assertEqual(self.ready(0)['fish'],26)
        self.assertEqual(sql("SELECT COUNT(*) FROM battle_ledger WHERE kind='lotteryWin'"),'3')
        subprocess.run(['php','-r',"""
            require 'lottery.php'; $counts=[0,0,0,0];
            for ($i=0;$i<1000;$i++) ++$counts[lotteryHits('007',sprintf('%03d',$i))];
            if ($counts!==[729,243,27,1]) exit(1);
        """],cwd=root,check=True)

    def test_lottery_recovery(self):
        from pathlib import Path
        root = Path(os.environ['XJ_TEST_SOCKET']).parent/'xiaoju'
        day = self.ready(0,lotteryVersion=1)['lottery']['day']
        cmd = ['php',str(root/'lottery-cron.php')]
        # Missed ticks, plus a race between two workers spanning three batches.
        sql('INSERT INTO lottery_tickets(uid,day,number,request_id,bought) VALUES '+
            ','.join(f"(1,{day-n},'000','{n:032x}',0)" for n in range(1,104)))
        workers = [subprocess.Popen(cmd) for _ in range(2)]
        self.assertEqual([w.wait(timeout=20) for w in workers],[0,0])
        self.assertEqual(sql("SELECT COUNT(*) FROM lottery_draws"),'103')
        self.assertEqual(sql("SELECT COUNT(*) FROM lottery_tickets WHERE settled IS NULL"),'0')
        self.assertEqual(sql("SELECT SUM(prize) FROM lottery_tickets"),sql("SELECT fish-5 FROM battle_accounts WHERE uid=1"))
        view = self.ready(0,lotteryVersion=1)['lottery']
        self.assertEqual(view['unread'],103)
        items = view['letters']
        while view['more']:
            view = self.command(0,'lottery',action='history',before=items[-1]['day'])
            items += view['letters']
        self.assertEqual([r['day'] for r in items], list(range(day-1,day-104,-1)))
        self.assertTrue(all(len(r['draw'])==3 and r['draw'].isdigit() for r in items))
        config = root/'config.php'
        original = config.read_text()
        try:
            config.write_text(original.replace('return json_decode', "return ['lottery_sales'=>false]+json_decode"))
            self.assertFalse(self.ready(0,lotteryVersion=1)['lottery']['sales'])
            self.command(0,'lottery',409,action='buy',day=day,number='000',event='b'*32)
            self.command(0,'lottery',action='read',day=day-102)
            self.assertEqual(self.ready(0,lotteryVersion=1)['lottery']['unread'],102)
        finally:
            config.write_text(original)
        old = self.tokens[0]
        fresh = self.post(Client(),'/api/cat/login',dict(username='testuser0',password='Independent-pass123!')).json['token']
        self.assertEqual(self.cat(0,'battle',dict(op='lottery',action='buy',day=day,number='000',event='b'*32)).status_code,401)
        self.tokens[0] = fresh
        self.assertNotEqual(fresh,old)
        self.assertEqual(self.ready(0,lotteryVersion=1)['lottery']['unread'],102)
        self.command(0,'lottery',action='buy',day=day,number='000',event='b'*32)
        self.assertEqual(self.ready(0,lotteryVersion=1)['lottery']['ticket'],'000')

    def test_compact_poll(self):
        self.accept()
        first = self.ready(0, pawVersion=1)
        self.assertIn('betBoard', first)
        fast = self.ready(0, pawVersion=1, standingsSince=first['now'])
        self.assertTrue(fast['reuseStandings'])
        self.assertNotIn('betBoard', fast)
        self.assertIn('matches', fast)
        self.assertEqual(fast['wallet'], first['wallet'])
        self.assertIn('leaders', self.ready(0, standingsSince=first['now']-11))
        self.assertIn('leaders', self.ready(0, standingsSince=first['now']+60))
        self.assertEqual(self.ready(0, roaming=True)['roamLease'], 5)
        self.assertEqual(self.ready(0, roaming=True, adaptiveSync=1)['roamLease'], 20)
        self.ready(0, roaming=False, adaptiveSync=1)
        self.assertEqual(sql('SELECT roam_until FROM battle_accounts WHERE uid=1'), '0')
        self.poll(1)
        full = self.poll(0, peopleStamp='')
        delta = self.poll(0, peopleStamp=full['peopleStamp'])
        self.assertTrue(delta['reusePeople'])
        self.assertNotIn('friends', delta)
        self.assertIn('events', delta)
        self.poll(1, enabled=False)
        changed = self.poll(0, peopleStamp=full['peopleStamp'])
        self.assertFalse(changed['friends'][0]['online'])
        self.assertNotEqual(full['peopleStamp'], changed['peopleStamp'])
        self.assertIn('friends', self.poll(0))

    def test_breaker_shared_pool(self):
        self.accept()
        def state(i):
            return self.ready(i,pawVersion=1,breakerVersion=1)['breaker']
        def act(i,action,code=200,**kw):
            return self.command(i,'breaker',code,action=action,**kw)
        for i in range(4):
            state(i)
            self.paw(i,'activity','open')
        self.assertEqual(state(0)['friends'][0]['id'],2)
        self.assertIsNone(self.ready(0,pawVersion=1)['breaker'])
        self.assertFalse(state(1)['friends'])
        state(0)
        car=dict(hull='courier',kit=[dict(k=k,x=x,y=y,a=a) for k,x,y,a in
                 [('tire',-72,36,0),('tire',64,36,0),('saw',89,20,0),('axe',57,-28,-7),('pin',49,3,0)]])
        act(0,'invite',403,peer=3,car=car)
        act(0,'invite',400,peer=2,car=dict(car,kit=[]))
        act(0,'invite',400,peer=2,car=dict(car,kit=car['kit']+[car['kit'][2]]))
        expired=act(0,'invite',peer=2,car=car)['id']
        act(1,'decline',id=expired)
        act(1,'accept',409,id=expired,car=car)
        self.paw(0,'activity','raceWin',400)
        key=act(0,'invite',peer=2,car=car)['id']
        self.assertFalse(state(2)['matches'])
        self.assertEqual(state(1)['matches'][0]['mine'],1)
        self.command(1,'accept',409,id=key)
        self.command(0,'challenge',409,peer=2)
        act(1,'accept',id=key,car=car)
        self.assertEqual(self.ready(2,pawVersion=1)['matches'],[])
        m=state(2)
        self.assertTrue(40<m['matches'][0]['deadline']-m['now']<=45)
        self.assertNotIn('result',m['matches'][0])
        self.assertNotIn('cars',m['matches'][0])
        act(2,'replay',409,id=key)
        act(1,'bet',403,id=key,stake=2,side=1)
        for _ in range(2): act(2,'bet',id=key,stake=2,side=0)
        act(2,'bet',409,id=key,stake=2,side=1)
        act(3,'bet',id=key,stake=3,side=1)
        self.assertEqual(state(2)['fish'],3)
        self.assertEqual(state(2)['matches'][0]['pool']['blueFish'],3)
        sql("UPDATE battle_matches SET deadline=UNIX_TIMESTAMP() WHERE phase='carOpen'")
        self.assertEqual(state(2)['matches'][0]['phase'],'carLive')
        self.assertEqual(act(2,'replay',id=key)['result']['win'],0)
        act(2,'bet',409,id=key,stake=1,side=1)
        sql("UPDATE battle_matches SET deadline=1 WHERE phase='carLive'")
        for i in (2,3):
            self.assertEqual(state(i)['fish'],5)
            self.assertEqual(self.ready(i,pawVersion=1,breakerVersion=1)['wallet']['bets'],0)
        self.assertEqual(state(0)['coins'],16)
        for both in (False,True):
            sql("UPDATE battle_matches SET accepted=1 WHERE phase='carDone'")
            key=act(0,'invite',peer=2,car=car)['id']
            act(1,'accept',id=key,car=car)
            act(2,'bet',id=key,stake=2,side=0)
            if both: act(3,'bet',id=key,stake=3,side=1)
            sql("UPDATE battle_matches SET deadline=1,report=JSON_SET(report,'$.win',1) WHERE phase='carOpen'")
            self.assertEqual(state(2)['fish'],8 if both else 5)
        for _ in range(2):
            self.assertEqual((state(2)['fish'],state(3)['fish']),(8,2))
            self.assertEqual((state(2)['coins'],state(3)['coins']),(16,14))
            self.assertEqual(state(0)['coins'],20)
            self.assertEqual(int(sql("SELECT profit FROM battle_bet_podium WHERE uid=3")),3)
        self.assertEqual(sql("SELECT kind FROM paw_ledger WHERE uid=3 AND delta=4"),'raceBet')
        # The very same pair may still duel in the octagon, but it cannot
        # grant this spectator a second daily reward for the same opponents.
        bout=self.command(0,'challenge',peer=2)['id']
        self.start_bout(bout)
        self.command(2,'bet',409,id=bout,side=0,stake=1,paw=True)
        self.assertEqual(state(2)['fish'],8)
        self.command(2,'bet',id=bout,side=0,stake=1,paw=False)
        self.assertEqual(state(2)['fish'],7)

    def test_ranked_appearance_snapshot(self):
        self.accept()
        spec = dict(id='apricot', name='杏子', style='bicolor', main='#FA8712', secondary='#FFFABC',
                    accent='#CA5012', eye='#DA9832', shape=dict(earSize=1.2))
        self.ready(0, card=dict(petID='apricot', petSpec=dict(spec, power=99), accessory='bow'))
        self.ready(1, card=dict(petID='cat-b', petSpec=dict(spec, id='cat-b', shape=dict(headSize=999))))
        key = self.command(0, 'challenge', peer=2)['id']
        self.start_bout(key)
        self.ready(0, card=dict(petID='another'))
        a,b = self.command(0, 'read', id=key)['fighters']
        self.assertEqual(a['petSpec'],spec)
        self.assertEqual(a['accessory'],'bow')
        self.assertNotIn('petSpec',b)
        self.assertEqual(b['petID'],'cat-b')

    def test_leashed_hits_ranked_only(self):
        self.accept()
        for i in range(3):
            self.ready(i)
        channel = str(uuid.uuid4())
        def send(i, kind, **body):
            self.assertEqual(self.send(i,2-i,channel,{kind:body}).status_code,200)
        def act(event, i=1, **extra):
            send(i,'happened',event=event,**extra)
        def hit():
            # Advance only the fixture's prior hit past the debounce window.
            sql('UPDATE cat_visit_state SET last_hit=last_hit-2')
            act('hit')
        send(0,'knock')
        send(1,'welcome')
        act('hit')  # not yet a guest
        send(0,'enter')
        act('hit',0)  # guest cannot punch on the host's behalf
        for e in ['feed','bully']:
            act(e)
        send(1,'fought',won=True)
        self.assertEqual(self.ready(1)['punchesToday'],0)
        hit()  # free visitor
        act('hit')  # immediate duplicate
        warning = self.ready(1)
        self.assertEqual((warning['punchesToday'],warning['conductPenalty']),(1,0))
        send(1,'bye')
        self.accept(2,1)
        channel = str(uuid.uuid4())
        def send(i, kind, **body):
            self.assertEqual(self.send(i,4-i,channel,{kind:body}).status_code,200)
        send(2,'knock')
        send(2,'enter')
        act('leash',seconds=600)
        hit()
        first = self.ready(1)
        self.assertEqual((first['power'],first['stamina'],first['conductPenalty']),(10,100,12))
        self.assertEqual(first['conductUntil'],(int((first['now']+28800)//86400)+1)*86400-28800)
        self.assertEqual(self.ready(0)['conductPenalty'],0)
        self.assertEqual(self.ready(2)['punchesToday'],0)
        invite = self.command(1,'challenge',peer=1)
        self.assertLess(invite['odds'],5000)
        self.assertEqual(invite['fighters'][0]['conductPenalty'],12)
        for key in ['conductPenalty','conductUntil','abusiveToday','punchesToday']:
            self.assertNotIn(key,self.ready(0)['matches'][0]['fighters'][0])
        for _ in range(3): hit()
        act('unleash')
        act('leash')
        hit()
        self.assertEqual(self.ready(1)['punchesToday'],5)
        self.assertEqual(self.ready(1)['conductPenalty'],24)
        sealed = self.start_bout(invite['id'],1,0)
        self.assertLess(sealed['odds'],invite['odds'])
        self.assertNotIn('conductPenalty',sealed['fighters'][0])
        self.assertEqual(self.ready(2)['matches'][0]['odds'],sealed['odds'])
        sql("UPDATE battle_ledger SET day=day-1 WHERE kind='punch'")
        state = self.ready(1)
        self.assertEqual((state['punchesToday'],state['conductPenalty']),(0,0))
        self.assertEqual(self.command(1,'read',id=invite['id'])['odds'],sealed['odds'])

    def test_leash_timeout_release_and_lan(self):
        self.accept()
        for i in range(2):
            self.ready(i,claw=True)
        for end in ['timeout','unleash']:
            channel = str(uuid.uuid4())
            def send(i,kind,**body):
                self.assertEqual(self.send(i,2-i,channel,{kind:body}).status_code,200)
            send(0,'grab')
            send(1,'grabbed')
            send(0,'happened',event='leash',seconds=10000)
            self.assertEqual(sql(f"SELECT host FROM cat_visit_state WHERE link_id='{channel}'"),'1')
            self.assertLessEqual(float(sql(f"SELECT until_ts-UNIX_TIMESTAMP() FROM cat_visit_state WHERE link_id='{channel}'")),601)
            if end=='timeout':
                send(0,'happened',event='hit')
                sql('UPDATE cat_visit_state SET until_ts=0')
            else:
                send(0,'happened',event='unleash')
            send(0,'happened',event='leash')
            sql('UPDATE cat_visit_state SET last_hit=0')
            send(0,'happened',event='hit')
        state = self.ready(0)
        self.assertEqual((state['punchesToday'],state['conductPenalty']),(1,0))
        day = int((state['now']+28800)//86400)
        lan = dict(kind='punch',event='e'*32,day=day)
        for _ in range(2):
            state = self.ready(0,efforts=[lan])
            self.assertEqual((state['conductPenalty'],state['effortAck'],state['stamina'],state['punchesToday']),(12,[lan['event']],100,2))
        self.assertEqual(self.cat(0,'poll',dict(peer_id='device000',battleVersion=2,efforts=[dict(lan,uid=2)])).status_code,400)
        late = dict(kind='abuse',event='f'*32,day=day-1)
        state = self.ready(1,efforts=[late])
        self.assertEqual((state['conductPenalty'],state['effortAck']),(0,[late['event']]))
        invitation = self.command(1,'challenge',peer=1)
        self.assertGreater(invitation['odds'],5000)

    def test_conduct_letters(self):
        self.accept()
        state = self.ready(0,conductVersion=0)
        self.assertIn('傻逼',state['conductWords'])
        self.assertNotIn('conductWords',self.ready(0,conductVersion=state['conductVersion']))
        self.ready(1)
        def letter(text,reply=None):
            ch = str(uuid.uuid4())
            knock = {'knock':{'letter':text,'profile':{'name':'傻逼'},'image':'fuck'}}
            self.assertEqual(self.send(0,2,ch,knock).status_code,200)
            if reply is not None:
                self.assertEqual(self.send(1,1,ch,{'bye':{'reply':reply}},True).status_code,200)
            return ch,knock
        letter('妈妈的 USB 接口，我操作一下！','你妈的生日是哪一天？')
        for i in range(2):
            self.assertEqual(self.ready(i)['conductPenalty'],0)
        ch,knock = letter('你个傻 · 逼！')
        self.assertEqual(self.send(0,2,ch,knock).status_code,200)
        state = self.ready(0)
        self.assertEqual((state['abusiveToday'],state['conductPenalty'],state['punchesToday']),(1,12,0))
        self.assertEqual(self.ready(1)['conductPenalty'],0)
        letter('下午好','ＦＵＣＫ！')
        self.assertEqual(self.ready(1)['conductPenalty'],12)
        letter('王八蛋')
        self.assertEqual(self.ready(0)['conductPenalty'],24)
        sql("UPDATE battle_ledger SET day=day-1 WHERE kind='abuse'")
        self.assertEqual(self.ready(0)['conductPenalty'],0)
        self.assertEqual(self.ready(1)['conductPenalty'],0)

    def test_hidden_styles_and_public_power_quote(self):
        self.accept()
        for i in range(3):
            self.ready(i)
        sql("UPDATE battle_accounts SET style=3")
        self.command(0,'style',400,style=2)
        self.command(0,'challenge',400,peer=2,style=2)
        sql("UPDATE battle_accounts SET stamina=15 WHERE uid=2")
        invite = self.command(0,'challenge',peer=2)
        key = invite['id']
        def check(m, expected, own=None):
            self.assertEqual(m['odds'],5000)
            self.assertEqual([p['style'] for p in m['fighters']],expected)
            for side,p in enumerate(m['fighters']):
                if side!=own:
                    self.assertFalse(set(p) & {'atk200','def200','speed','crit','evade'})
        check(invite,[-1,-1],0)
        check(self.ready(1)['matches'][0],[-1,-1],1)
        self.command(1,'accept',400,id=key,style=1)
        self.command(0,'pick',400,id=key,style=3)
        sealed = self.start_bout(key)
        self.assertEqual(sealed['phase'],'sealed')
        self.assertTrue(sealed['randomStyles'])
        self.assertTrue(self.ready(1)['randomStyles'])
        def saved():
            return sql("SELECT CONCAT(header,report) FROM battle_matches")
        immutable = saved()
        styles = json.loads(sql("SELECT JSON_EXTRACT(header,'$.fighters[*].style') FROM battle_matches"))
        self.assertTrue(all(v in range(4) for v in styles))
        check(sealed,[-1,styles[1]],1)
        check(self.ready(2)['matches'][0],[-1,-1])
        self.assertEqual(self.command(1,'accept',id=key),sealed)
        self.command(1,'pick',400,id=key,style=1)
        self.command(0,'decline',id=key)
        self.assertEqual(saved(),immutable)
        sql('UPDATE battle_matches SET deadline=UNIX_TIMESTAMP()-1')
        check(self.command(0,'read',id=key),[styles[0],-1],0)
        check(self.command(2,'read',id=key),[-1,-1])
        self.assertEqual(saved(),immutable)

    def test_preupgrade_picks_are_resealed_once(self):
        self.accept()
        for i in range(3): self.ready(i)
        key = self.command(0,'challenge',peer=2)['id']
        sql("UPDATE battle_matches SET accepted=UNIX_TIMESTAMP()-2,phase='picking',"
            "header=JSON_SET(header,'$.fighters[0].style',2,'$.fighters[1].style',-1,'$.odds',7500)")
        m = self.ready(1)['matches'][0]
        self.assertEqual((m['phase'],m['odds'],m['randomStyles']),('sealed',5000,True))
        original = sql("SELECT CONCAT(header,report) FROM battle_matches")
        self.command(1,'accept',id=key)
        self.assertEqual(original,sql("SELECT CONCAT(header,report) FROM battle_matches"))

    def test_monday_medal_and_migration(self):
        state = self.ready(0)
        week = state['weekStart']
        self.assertEqual((week+288000)%604800,0)
        self.assertLessEqual(week,state['now'])
        self.assertLess(state['now'],week+604800)
        self.assertEqual(state['medals'],[])
        old = week-604800
        # Last week's tied leaders. Last second breaks the tie, then Monday
        # starts with the opposite winner, all published by delayed workers.
        for k,w,t in [('a',1,old),('b',2,old+1),('c',2,week-0.01),('d',1,week)]:
            sql(f"INSERT INTO battle_matches(id,a,b,pair_key,phase,deadline,header) VALUES('{k}',1,2,'1-2','done',0,'{{}}');"
                f"INSERT INTO battle_bulletins(bout,winner,loser,ko,reveal_at) VALUES('{k}',{w},{3-w},0,{t})")
        # An idle week, and an earlier draw resolved by uid.
        sql(f"INSERT INTO battle_weekly VALUES({old-1209600},1,1,1),({old-1209600},2,1,1)")
        from pathlib import Path
        cron = Path(os.environ['XJ_TEST_SOCKET']).parent/'xiaoju'/'lottery-cron.php'
        workers = [subprocess.Popen(['php',str(cron)]) for _ in range(2)]
        self.assertEqual([w.wait(timeout=20) for w in workers],[0,0])
        self.assertEqual(sql("SELECT COUNT(*) FROM battle_medals"),'2')
        a = self.ready(0)
        self.assertEqual((a['myRank'],a['leaders'][0]['wins'],a['leaders'][0]['losses']),(1,1,0))
        self.assertEqual(a['medals'],[dict(weekStart=old-1209600,wins=1,losses=1)])
        self.assertEqual(self.ready(2)['medals'],[])
        for _ in range(2):
            b = self.ready(1)
            self.assertEqual(b['myRank'],2)
            self.assertEqual(b['medals'],[dict(weekStart=old,wins=2,losses=1)])
        self.assertEqual(sql("SELECT COUNT(*) FROM battle_medals"),'2')
        sql("DROP TABLE battle_weekly,battle_medals; DELETE FROM xj_locks WHERE id=8")
        migrated = self.ready(0)
        self.assertEqual(migrated['leaders'],a['leaders'])
        self.assertEqual(migrated['medals'],[])
        self.assertEqual(sql('SELECT COUNT(*) FROM battle_weekly'),'2')

    def test_public_podium_and_bulletins(self):
        self.accept()
        for i in range(3):
            self.assertEqual(self.ready(i)['leaders'], [])
        key = self.command(0, 'challenge', peer=2)['id']
        self.start_bout(key)
        sql("UPDATE battle_matches SET deadline=UNIX_TIMESTAMP()-1")
        result = self.command(0, 'read', id=key)
        winner = result['report']['winner']
        last = result['report']['events'][-1]['contactMs'] / 1000
        ko = 1.6 if result['report']['endReason'] == 'ko' else 0
        reveal = float(sql('SELECT reveal_at FROM battle_bulletins'))
        self.assertAlmostEqual(reveal - result['playAt'], last + 7.1 + .28 + ko + 3.2 + .8, delta=.01)
        self.assertEqual(self.ready(2)['bulletins'], [])
        self.assertEqual(self.ready(winner)['leaders'], [])
        self.assertEqual(sql('SELECT COUNT(*) FROM battle_bulletins'), '1')
        sql('UPDATE battle_bulletins SET reveal_at=UNIX_TIMESTAMP()-1')
        stranger = self.ready(2)
        self.assertEqual(sql("SELECT COUNT(*) FROM battle_ledger WHERE kind='watchFish'"),'0')
        self.assertEqual(stranger['myRank'], 0)
        self.assertEqual([r['wins'] for r in stranger['leaders']], [1,0])
        self.assertEqual(len(stranger['bulletins']),1)
        news = stranger['bulletins'][0]
        self.assertTrue(news['crowned'])
        self.assertTrue(news['winner'].startswith('隐身猫·'))
        self.assertEqual(news['winner'],stranger['leaders'][0]['name'])
        self.assertNotIn(key,json.dumps(stranger))
        self.assertEqual(self.ready(winner)['myRank'],1)
        self.assertTrue(self.ready(winner)['leaders'][0]['mine'])
        self.assertIsNone(stranger['championPeer'])
        self.assertEqual(self.ready(1-winner)['championPeer'],winner+1)
        self.assertEqual(self.ready(1-winner)['myRank'],2)
        self.assertEqual(self.ready(winner)['bulletins'][0]['key'],news['key'])
        self.assertEqual(self.ready(1-winner)['bulletins'][0]['winner'],'猫'+str(winner))
        self.assertEqual(sql('SELECT SUM(wins), SUM(losses) FROM battle_podium'),'1\t1')
        self.assertEqual(self.cat(winner,'visibility',dict(visibility='public')).status_code,200)
        self.assertEqual(self.ready(2)['leaders'][0]['name'],'猫'+str(winner))
        sql('UPDATE battle_bulletins SET reveal_at=UNIX_TIMESTAMP()-100')
        self.assertEqual(self.ready(2)['bulletins'],[])
        self.assertEqual(len(self.ready(2)['leaders']),2)

    def test_bet_board_backfill_and_full_ranks(self):
        # A legacy result without a bulletin, a void and a yet-to-be-revealed result.
        for key, phase in [('a','done'),('b','void'),('c','done')]:
            sql(f"INSERT INTO battle_matches(id,a,b,pair_key,phase,deadline,header) VALUES('{key}',1,2,'1-2','{phase}',0,'{{}}');"
                f"INSERT INTO battle_seats(bout,uid,stake,payout) VALUES('{key}',3,3,1)")
        sql("INSERT INTO battle_bulletins(bout,winner,loser,ko,reveal_at) VALUES('c',1,2,0,UNIX_TIMESTAMP()+60);"
            "DELETE FROM xj_locks WHERE id=6")
        board = self.ready(2)['betBoard']
        self.assertEqual((board['total'],board['myRank'],board['myProfit']),(1,1,-2))
        self.assertTrue(board['rows'][0]['mine'])
        sql('UPDATE battle_bulletins SET reveal_at=0')
        self.assertEqual(self.ready(2)['betBoard']['myProfit'],-4)
        sql('DELETE FROM xj_locks WHERE id=6')
        self.assertEqual(self.ready(2)['betBoard']['myProfit'],-4)
        sql("INSERT INTO users(id,username,nickname,password,created) VALUES " +
            ",".join(f"({i},'testuser{i}','猫{i}','x',0)" for i in range(4,26)))
        sql("INSERT INTO battle_bet_podium(uid,profit,alias_code) VALUES " +
            ",".join(f"({i},0,'{i}')" for i in [1,2,*range(4,26)]))
        self.assertEqual(self.ready(1)['betBoard']['myRank'],2)
        board = self.ready(2)['betBoard']
        self.assertEqual(board['myRank'],25)
        self.assertEqual([r['rank'] for r in board['rows']],[*range(1,21),25])
        self.assertTrue(board['rows'][-1]['mine'])
        sql("UPDATE battle_bet_podium SET profit=-9 WHERE uid=1")
        board = self.ready(2)['betBoard']
        self.assertEqual((board['myRank'],board['myProfit']),(24,-4))
        self.assertFalse(any(r['mine'] for r in board['rows']))
        self.assertEqual(board['rows'][-1]['profit'],-9)

    def test_reigning_champion_and_migration(self):
        for i in range(3):
            self.ready(i)
        sql("UPDATE battle_accounts SET wins=3,losses=2 WHERE uid=1; UPDATE battle_accounts SET wins=3, losses=3 WHERE uid=2; DELETE FROM xj_locks WHERE id=4")
        migrated = self.ready(0)
        self.assertEqual((migrated['wins'],migrated['losses']),(3,2))
        self.assertEqual(sql('SELECT wins,losses FROM battle_podium WHERE uid=1'),'3\t2')
        self.assertEqual(migrated['myRank'],0)
        self.assertEqual(migrated['bulletins'],[])
        self.assertEqual(self.ready(1)['myRank'],0)
        for n in range(2):
            bout = str(n+10)*16
            sql("INSERT INTO battle_matches(id,a,b,pair_key,phase,deadline,header) VALUES('%s',2,1,'1-2','done',0,'{}'); " % bout +
                "INSERT INTO battle_bulletins(bout,winner,loser,ko,reveal_at) VALUES('%s',2,1,1,UNIX_TIMESTAMP()-1)" % bout)
            board = self.ready(2)
            self.assertEqual(len(board['bulletins']),n+1)
            self.assertEqual(board['bulletins'][-1]['crowned'],n==0)
            self.assertEqual(self.ready(0)['myRank'],2)
            self.assertEqual(self.ready(1)['myRank'],1)
            self.assertEqual(self.ready(1)['leaders'][0]['wins'],1+n)

    def paw(self, i, kind, item, code=200, event=None):
        return self.command(i,'paw',code,kind=kind,item=item,event=event or uuid.uuid4().hex)

    def test_paw_wallet(self):
        self.ready(0,pawVersion=1)
        for key in ['open','open','care','catch']:
            w=self.paw(0,'activity',key)['wallet']
        self.assertEqual((w['balance'],w['earned'],w['stamps']),(24,12,1))
        sql('UPDATE battle_accounts SET fish=2, fish_day=0 WHERE uid=1')
        self.paw(0,'fish','0',400)
        self.paw(0,'fish','4',400)
        self.paw(0,'fish','2',event='f'*32)
        self.paw(0,'fish','2',event='f'*32)
        self.paw(0,'fish','1',409,event='f'*32)
        self.paw(0,'fish','2',409)
        w=self.paw(0,'fish','1')['wallet']
        self.assertEqual((w['balance'],w['bought'],self.ready(0)['fish']),(0,3,8))
        self.paw(0,'buy','yarn',409)
        self.paw(0,'fish','1',409)
        for item in ['catch','catch','caught','mouse','trip','play','tend']:
            w=self.paw(0,'activity',item)['wallet']
        self.assertEqual((w['balance'],w['earned']),(12,24))
        sql("UPDATE paw_wallets SET day=day-1,stamps=4 WHERE uid=1")
        self.paw(0,'activity','play')
        w=self.paw(0,'activity','care')['wallet']
        self.assertEqual((w['balance'],w['bought'],w['stamps']),(42,0,0))
        self.paw(0,'buy','yarn')
        self.paw(0,'buy','yarn',409)
        self.paw(0,'fish','3',409)
        self.assertEqual(self.ready(0,pawVersion=1)['wallet']['balance'],18)
        self.assertEqual(self.ready(0)['fish'],8)

    def test_paw_effects_and_local_prints(self):
        self.ready(0,pawVersion=1)
        self.paw(0,'activity','open')
        self.paw(0,'activity','care')
        self.paw(0,'activity','catch')
        self.assertEqual(self.paw(0,'activity','catch')['wallet']['craftVersion'],1)
        self.paw(0,'use','paper',event='a'*32)
        self.paw(0,'use','paper',event='a'*32)
        self.paw(0,'use','bubbles',409,event='a'*32)
        self.paw(0,'use','fish',400)
        self.paw(0,'print','a.png',400)
        self.paw(0,'use','bubbles')
        self.paw(0,'use','bouquet')
        for _ in range(2):
            w=self.paw(0,'print','f'*32)['wallet']
            self.assertEqual((w['balance'],w['earned']),(1,14))
        self.paw(0,'use','paper',409)
        self.assertEqual(self.ready(0)['fish'],5)
        self.assertEqual(sql("SELECT COUNT(*) FROM paw_ledger WHERE kind IN ('use','print')"),'4')

    def test_paw_upgrades_and_themes(self):
        self.ready(0,pawVersion=1)
        sql("UPDATE paw_wallets SET balance=3000 WHERE uid=1")
        self.paw(0,'buy','up.tree',409)
        self.paw(0,'buy','up.shelf',400)
        self.paw(0,'legacyUpgrade','tree',400)
        w=self.paw(0,'legacyUpgrade','up.tree')['wallet']
        self.assertNotIn('tree',w['items'])
        self.paw(0,'buy','tree')
        self.paw(0,'buy','up.tree',409)
        self.paw(0,'buy','up.tank',event='c'*32)
        w=self.paw(0,'buy','up.tank',event='c'*32)['wallet']
        self.assertEqual(w['balance'],3000-216-120-120)
        self.paw(0,'buy','up.tank',409)
        for key in ('theme.cream','theme.forest','theme.night'):
            w=self.paw(0,'buy',key)['wallet']
            self.paw(0,'buy',key,409)
        self.assertEqual(w['balance'],1104)
        self.assertEqual(self.ready(0,pawVersion=1)['wallet']['items'],w['items'])
        self.assertEqual(self.ready(0)['fish'],5)
        self.ready(1,pawVersion=1)
        self.paw(1,'buy','theme.night',409)
        self.assertEqual(self.ready(1,pawVersion=1)['wallet']['items'],[])

    def test_paw_bet_release(self):
        self.accept()
        for i in range(3): self.ready(i,pawVersion=1)
        self.paw(2,'activity','open')
        def start():
            key=self.command(0,'challenge',peer=2)['id']
            self.start_bout(key)
            return key
        key=start()
        for _ in range(2): self.command(2,'bet',id=key,side=0,stake=1,paw=True)
        self.assertEqual(self.ready(2,pawVersion=1)['wallet']['bets'],1)
        sql("UPDATE battle_matches SET deadline=UNIX_TIMESTAMP()-1,report='{}'")
        self.assertEqual(self.ready(2,pawVersion=1)['wallet']['bets'],0)
        self.assertEqual(self.ready(2)['fish'],5)
        sql('UPDATE battle_matches SET accepted=0')
        key=start()
        self.command(2,'bet',id=key,side=1,stake=1,paw=True)
        sql("UPDATE battle_matches SET deadline=UNIX_TIMESTAMP()-1")
        result=self.command(2,'read',id=key)['report']
        self.assertEqual(self.ready(2,pawVersion=1)['wallet']['balance'],12)
        self.paw(2,'collect',key,409)
        sql("UPDATE battle_bulletins SET reveal_at=UNIX_TIMESTAMP()-1")
        reward=6 if result['winner']==1 else 2
        for _ in range(2):
            state=self.ready(2,pawVersion=1)
            self.assertEqual(state['wallet']['balance'],12+reward)
            self.assertEqual(state['matches'][0]['pawReward'],reward)
        self.paw(2,'collect',key)
        self.paw(2,'collect',key,409)
        self.paw(2,'frame',key)
        history=self.command(2,'paw',kind='history')
        self.assertEqual(history['frames'],[key])
        self.assertEqual(history['wallet']['balance'],reward+4)
        sql('UPDATE battle_matches SET accepted=0')
        key=start()
        self.command(2,'bet',409,id=key,side=1,stake=1,paw=True)
        self.command(2,'bet',id=key,side=1,stake=1,paw=False)

    def test_paw_daily_pairs(self):
        client=Client()
        creds=dict(username='testuser3',password='Independent-pass123!')
        self.assertEqual(self.post(client,'/api/register',dict(**creds,nickname='观众',
            invitation='temporary-test-only')).status_code,200)
        self.clients.append(client)
        self.tokens.append(self.post(client,'/api/cat/login',creds).json['token'])
        for a,b in [(0,1),(0,2),(1,2)]: self.accept(a,b)
        for i in range(4): self.ready(i,pawVersion=1)
        def match(a,b,want,legacy=False):
            key=self.command(a,'challenge',peer=b+1)['id']
            self.start_bout(key,a,b)
            ticket=next(m for m in self.ready(3,pawVersion=1)['matches'] if m['id']==key)
            self.assertEqual(ticket['pawEligible'],want)
            if not want:
                fish=self.ready(3)['fish']
                self.command(3,'bet',409,id=key,side=0,stake=1,paw=True)
                self.assertEqual(self.ready(3)['fish'],fish)
            self.command(3,'bet',id=key,side=0,stake=1,**({} if legacy else {'paw':want}))
            sql('UPDATE battle_matches SET deadline=UNIX_TIMESTAMP()-1,accepted=0')
            self.ready(3)
            sql('UPDATE battle_bulletins SET reveal_at=UNIX_TIMESTAMP()-1')
            sql('UPDATE battle_accounts SET stamina=100')
            return self.ready(3,pawVersion=1)['wallet']['bets']
        self.assertEqual(match(0,1,True,legacy=True),0)
        self.assertEqual(match(0,1,True),1)
        self.assertEqual(match(1,0,False),1)
        self.assertEqual(match(0,2,True),2)
        self.assertEqual(match(1,2,False),2)
        self.assertEqual(sql("SELECT COUNT(*) FROM paw_ledger WHERE uid=4 AND kind='arena'"),'2')

    def test_open_arena(self):
        self.accept()
        self.ready(0,card=dict(petID='private-cat'))
        self.ready(1)
        self.ready(2,enabled=False)
        key = self.command(0,'challenge',peer=2)['id']
        self.assertEqual(self.ready(2,enabled=False)['matches'],[])
        self.command(2,'read',404,id=key)
        sealed = self.start_bout(key)
        self.assertEqual(sealed['phase'],'sealed')
        state = self.ready(2,enabled=False)
        ticket = state['matches'][0]
        self.assertEqual(ticket['id'],key)
        self.assertTrue(40 < ticket['deadline']-state['now'] <= 45)
        self.assertNotIn('report',ticket)
        self.assertEqual([c['uid'] for c in ticket['fighters']],[-1,-2])
        self.assertNotIn('private-cat',json.dumps(ticket))
        self.command(1,'bet',403,id=key,side=1,stake=1)
        bet = self.command(2,'bet',id=key,side=1,stake=2)
        self.assertEqual(bet['fighters'],ticket['fighters'])
        self.assertEqual(self.ready(2)['fish'],3)
        sql('UPDATE battle_matches SET deadline=UNIX_TIMESTAMP()-1')
        live = self.ready(2)['matches'][0]
        self.assertGreater(live['endsAt'],live['playAt'])
        self.assertIn('report',self.command(2,'read',id=key))
        self.assertEqual(self.cat(0,'visibility',dict(visibility='public')).status_code,200)
        self.assertEqual(self.command(2,'read',id=key)['fighters'][0]['name'],'猫0')

    def test_join_live_after_accept(self):
        self.accept()
        self.ready(0)
        self.ready(1)
        key = self.command(0,'challenge',peer=2)['id']
        self.assertEqual(self.start_bout(key)['phase'],'done')
        self.assertEqual(self.ready(2)['matches'][0]['id'],key)
        self.command(2,'bet',409,id=key,side=0,stake=1)
        self.assertIn('report',self.command(2,'read',id=key))
        self.assertEqual(self.ready(2)['matches'][0]['stake'],0)

    def test_watch_bonus(self):
        import concurrent.futures
        self.accept()
        for i in range(3): self.ready(i)
        key=self.command(0,'challenge',peer=2)['id']
        self.start_bout(key)
        m=self.ready(2)['matches'][0]
        self.assertTrue(m['watchDraw'])
        self.assertFalse(m['watchJoined'])
        self.command(2,'read',400,id=key,watchFish=2)
        self.assertEqual(sql('SELECT COUNT(*) FROM battle_seats'),'2')
        sql("UPDATE battle_accounts SET fish=0 WHERE uid=3")
        for _ in range(2):
            m=self.command(2,'read',id=key)
            self.assertTrue(m['watchJoined'])
            self.assertNotIn('watchFish',m)
        sql("UPDATE battle_matches SET deadline=UNIX_TIMESTAMP()-1")
        self.assertNotIn('watchFish',self.command(2,'read',id=key))
        self.assertEqual(self.ready(2)['fish'],0)
        sql("UPDATE battle_bulletins SET reveal_at=UNIX_TIMESTAMP()-1")
        with concurrent.futures.ThreadPoolExecutor(3) as pool:
            states=list(pool.map(self.ready,range(3)))
        bonus=states[2]['matches'][0]['watchFish']
        self.assertIn(bonus,range(3))
        for state in states[:2]:
            self.assertNotIn('watchFish',state['matches'][0])
        for _ in range(3):
            self.assertEqual(self.command(2,'read',id=key)['watchFish'],bonus)
            self.assertEqual(self.ready(2)['fish'],bonus)
        self.assertEqual(sql("SELECT COUNT(*) FROM battle_ledger WHERE kind='watchFish'"),'1')
        self.assertEqual(sql("SELECT fish FROM battle_ledger WHERE kind='watchFish' AND uid=3"),str(bonus))
        # Explicit zero must survive serialization, including a replay.
        sql("UPDATE battle_ledger SET fish=0 WHERE kind='watchFish'")
        self.assertEqual(self.ready(2)['matches'][0]['watchFish'],0)
        self.assertEqual(self.command(2,'read',id=key)['watchFish'],0)

    def test_arena_live_support_and_reveal(self):
        self.accept()
        for i in (3,4,5,6):
            client = Client()
            creds = dict(username='testuser'+str(i),password='Independent-pass123!')
            self.assertEqual(self.post(client,'/api/register',dict(**creds,nickname='观众'+str(i),
                invitation='temporary-test-only')).status_code,200)
            self.clients.append(client)
            self.tokens.append(self.post(client,'/api/cat/login',creds).json['token'])
        for i in range(5):
            self.ready(i)
        key = self.command(0,'challenge',peer=2)['id']
        self.start_bout(key)
        def ticket(i):
            return next(m for m in self.ready(i)['matches'] if m['id']==key)
        empty = dict(redFans=0,blueFans=0,redFish=0,blueFish=0)
        self.assertEqual(ticket(2)['support'],empty)
        for _ in range(2):
            self.command(2,'bet',id=key,side=0,stake=2)
        self.assertEqual(ticket(3)['support'],dict(empty,redFans=1,redFish=2))
        self.command(3,'bet',id=key,side=1,stake=4)
        totals = dict(redFans=1,blueFans=1,redFish=2,blueFish=4)
        for i in range(5):
            m=ticket(i)
            self.assertEqual(m['support'],totals)
            self.assertNotIn('winnerSide',m)
            self.assertEqual(m['stake'],[0,0,2,4,0][i])
        sql('UPDATE battle_matches SET deadline=UNIX_TIMESTAMP()-1')
        report=self.command(4,'read',id=key)['report']
        self.assertEqual(ticket(4)['support'],totals)
        self.assertNotIn('winnerSide',ticket(2))
        self.assertEqual(self.ready(2)['betBoard']['rows'],[])
        self.command(4,'bet',409,id=key,side=1,stake=3)
        sql('UPDATE battle_bulletins SET reveal_at=UNIX_TIMESTAMP()-1')
        for i in range(5):
            m=ticket(i)
            self.assertEqual(m['winnerSide'],report['winner'])
            self.assertEqual(m['support'],totals)
            self.assertEqual(m['payout'],m['stake']*2 if m['side']==report['winner'] else 0)
            if i<2:
                self.assertNotIn('watchFish',m)
            else:
                self.assertIn(m['watchFish'],range(3))
                self.assertTrue(m['watchJoined'])
                self.assertEqual(self.command(i,'read',id=key)['watchFish'],m['watchFish'])
            self.assertEqual(self.ready(i)['fish'],5-m['stake']+m['payout']+m.get('watchFish',0))
        self.assertEqual(sql("SELECT COUNT(*) FROM battle_ledger WHERE kind='watchFish'"),'3')
        self.ready(5)
        self.command(5,'read',404,id=key)
        board = self.ready(4)['betBoard']
        self.assertEqual((board['total'],board['myRank']),(2,0))
        self.assertEqual([r['profit'] for r in board['rows']], [2,-4] if report['winner']==0 else [4,-2])
        for r in board['rows']:
            self.assertEqual(set(r),{'name','rank','profit','mine'})
            self.assertTrue(r['name'].startswith('隐身猫·'))
        self.assertEqual(self.ready(2)['betBoard']['myRank'],1+report['winner'])
        self.assertEqual(self.ready(3)['betBoard']['myProfit'],4 if report['winner'] else -4)
        self.assertEqual(self.ready(4)['betBoard'],board)
        sql('UPDATE battle_matches SET deadline=UNIX_TIMESTAMP()-40')
        self.assertEqual(ticket(4)['winnerSide'],report['winner'])
        sql('UPDATE battle_bulletins SET reveal_at=UNIX_TIMESTAMP()-15')
        self.assertEqual(self.ready(4)['matches'],[])
        def badge():
            return self.command(4,'paw',kind='history')['reports'][0]['minority']
        self.assertFalse(badge())
        # Frozen outcome, vary the public seat totals in this disposable fixture.
        winner=report['winner']
        sql(f"UPDATE battle_seats SET side={1-winner},stake=2 WHERE bout='{key}' AND uid IN (3,4)")
        sql(f"UPDATE battle_seats SET side={winner},stake=3 WHERE bout='{key}' AND uid=5")
        sql(f"INSERT INTO battle_seats(bout,uid,side,stake) VALUES('{key}',6,{1-winner},3)")
        self.assertFalse(badge())  # only four bettors
        sql(f"UPDATE battle_seats SET stake=2 WHERE bout='{key}' AND uid=6")
        sql(f"INSERT INTO battle_seats(bout,uid,side,stake) VALUES('{key}',7,{1-winner},1)")
        self.assertTrue(badge())   # exactly 3 of 10
        sql(f"UPDATE battle_seats SET stake=4 WHERE bout='{key}' AND uid=5")
        self.assertFalse(badge())
        sql(f"UPDATE battle_seats SET side={1-winner} WHERE bout='{key}' AND uid=5")
        self.assertFalse(badge())

    def test_battle_protected_report_and_wallet(self):
        self.accept()
        self.accept(0, 2)
        self.accept(1, 2)
        for i in range(3):
            self.ready(i)
        m = self.command(0, 'challenge', peer=2)
        key = m['id']
        self.command(0, 'accept', 403, id=key)
        self.command(2, 'read', 404, id=key)
        self.command(1, 'style', 400, style=2)
        self.command(1, 'accept', 400, id=key, winner=1)
        sealed = self.start_bout(key)
        self.assertEqual(sealed['phase'], 'sealed')
        self.assertEqual(self.command(1,'accept',id=key), sealed)
        for r in (sealed, self.ready(2)['matches'][0], self.command(2, 'read', id=key)):
            self.assertFalse(set(r) & {'report','winner','awards','playAt','events','rolls'})
        self.command(0, 'bet', 403, id=key, side=0, stake=1)
        self.command(2, 'bet', 400, id=key, side=0, stake=6)
        for _ in range(2):
            self.command(2, 'bet', id=key, side=0, stake=5)
        self.command(2, 'bet', 409, id=key, side=1, stake=1)
        self.assertEqual(self.ready(2)['fish'], 0)
        pending = [dict(event='a'*32,kind='casual',won=True)]
        self.assertEqual(self.ready(0, efforts=pending)['effortAck'],[])
        self.assertEqual(self.ready(0)['stamina'],100)
        sql("UPDATE battle_matches SET deadline=UNIX_TIMESTAMP()-1")
        result = self.command(0, 'read', id=key)
        self.assertEqual(result['phase'], 'done')
        self.assertNotIn('rolls',result['report'])
        for i in (2, 1, 0):
            self.assertEqual(result['report'], self.command(i, 'read', id=key)['report'])
        win = result['report']['winner']
        self.assertEqual(self.ready(2)['fish'], 10 if win==0 else 0)
        self.assertEqual(self.ready(win)['stamina'],80)
        self.assertEqual(self.ready(1-win)['stamina'],70)
        self.assertEqual(self.ready(0, efforts=pending)['stamina'],70 if win==0 else 60)
        self.assertEqual(self.ready(win)['xp'],20)
        self.assertEqual(self.ready(1-win)['xp'],15)
        self.assertEqual(sql("SELECT COUNT(*) FROM battle_ledger WHERE kind='fight'"),'2')
        self.command(1,'challenge',409,peer=1)

    def test_battle_expiration_refund_and_pending(self):
        self.accept()
        self.accept(0,2)
        self.accept(1,2)
        for i in range(3):
            self.ready(i)
        key = self.command(0,'challenge',peer=2)['id']
        sql('UPDATE battle_matches SET deadline=0')
        self.assertEqual(self.command(1,'accept',id=key)['phase'],'expired')
        key = self.command(0,'challenge',peer=2)['id']
        self.start_bout(key)
        self.command(2,'bet',id=key,side=1,stake=3)
        self.command(0,'grow',source='feed',event='feedAmid')
        self.assertEqual(self.ready(0)['xp'],5)
        sql("UPDATE battle_matches SET report=NULL,deadline=UNIX_TIMESTAMP() WHERE phase='sealed'")
        self.assertEqual(self.command(0,'read',id=key)['phase'],'void')
        self.assertEqual(self.ready(2)['betBoard']['total'],0)
        self.assertEqual(self.ready(0)['xp'],10)
        self.assertEqual(self.ready(0)['wins'],0)
        self.assertEqual(self.ready(2)['fish'],5)
        self.assertEqual(self.ready(2)['fish'],5)
        self.assertEqual(sql("SELECT COUNT(*) FROM battle_ledger WHERE kind='refund'"),'1')
        key = self.command(0,'challenge',peer=2)['id']
        self.start_bout(key)
        self.command(0,'grow',source='feed',event='secondFeed')
        sql("UPDATE battle_matches SET deadline=UNIX_TIMESTAMP() WHERE phase='sealed'")
        self.command(2,'bet',409,id=key,side=0,stake=1)
        result = self.command(0,'read',id=key)
        self.assertEqual(self.ready(0)['stamina'],result['awards'][0]['stamina']+15)
        self.assertEqual(self.ready(0)['xp'],15+result['awards'][0]['xp'])

    def test_battle_casual_legacy_growth(self):
        self.accept()
        p = self.ready(0,card={'petID':'siamese-v2'}, power=100)
        self.assertEqual((p['power'],p['style'],p['xp']), (10,-1,5))
        self.command(0,'challenge',409,peer=2)
        self.ready(1)
        self.command(0,'style',400,style=3)
        sql('UPDATE battle_accounts SET stamina=10 WHERE uid=1')
        self.command(0,'challenge',409,peer=2)
        for _ in range(2):
            self.command(0,'grow',source='feed',event='firstFeed')
        p = self.ready(0)
        self.assertEqual((p['stamina'],p['style'],p['xp']), (25,-1,10))
        self.command(0,'grow',400,source='fight',event='fakeEvent')
        invitation = self.command(0,'challenge',peer=2)
        self.command(1,'decline',id=invitation['id'])
        self.assertEqual(self.command(1,'accept',id=invitation['id'])['phase'],'declined')
        for n in range(3):
            sql("UPDATE battle_matches SET accepted=accepted-601")
            m = self.command(0,'challenge',peer=2)
            self.assertEqual(m['fighters'][0]['winXP'],15 if n<2 else 0)
            done = self.start_bout(m['id'])
            self.assertEqual(done['phase'],'done')
            sql('UPDATE battle_accounts SET stamina=100')
        self.assertEqual(sql("SELECT MAX(xp) FROM battle_ledger WHERE ref='"+m['id']+"'"),'0')

    def setUp(self):
        self.assertEqual(Client().get('/healthz').json,{'ok':True})
        tables = 'battle_medals battle_weekly lottery_tickets lottery_draws paw_bets paw_ledger paw_wallets battle_bulletins battle_bet_podium battle_podium battle_pending battle_odds battle_seats battle_matches battle_ledger battle_accounts cat_visit_state cat_events cat_links cat_devices cat_friends cat_profiles sessions messages chat_reads users rate_limits'
        sql('SET FOREIGN_KEY_CHECKS=0;'+''.join('TRUNCATE '+t+';' for t in tables.split()))
        self.app = SimpleNamespace(test_client=Client)
        self.headers = {'X-Chat-Request':'1','Origin':ORIGIN}
        self.clients = [Client() for _ in range(4 if self._testMethodName=="test_breaker_shared_pool" else 3)]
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
