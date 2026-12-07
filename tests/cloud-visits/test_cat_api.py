import sys, json, sqlite3, uuid, unittest
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[2]/'server/xiaoju'))
from test_chat import ChatTests

class CatTests(ChatTests):
 def setUp(self):
  super().setUp()
  self.tokens=[]
  for i,c in enumerate(self.clients):
   r=self.post(c,'/api/cat/login',{'username':'testuser'+str(i),'password':'Independent-pass123!'})
   self.assertEqual(r.status_code,200,r.json);self.tokens.append(r.json['token'])
  for i in range(3):self.poll(i)
 def cat(self,i,path,body):
  return self.clients[i].post('/api/cat/'+path,json=body,headers=dict(self.headers,Authorization='Bearer '+self.tokens[i]))
 def poll(self,i,**kw):
  body=dict(peer_id='device00'+str(i),name='猫'+str(i),door='open',version=7,enabled=True,after=0);body.update(kw)
  r=self.cat(i,'poll',body);self.assertEqual(r.status_code,200,r.json);return r.json
 def accept(self,a=0,b=1):
  self.assertEqual(self.cat(a,'friends/request',{'username':'testuser'+str(b)}).status_code,201)
  self.assertEqual(self.cat(b,'friends/'+str(a+1),{'action':'accept'}).status_code,200)
 def send(self,i,peer,channel=None,message=None,closing=False):
  return self.cat(i,'send',dict(peer=peer,channel=channel or str(uuid.uuid4()),message=json.dumps(message) if message is not None else None,closing=closing))
 def test_friend_consent_and_revocation(self):
  ch=str(uuid.uuid4());knock={'knock':{'profile':{'name':'猫'}}}
  self.assertEqual(self.send(0,2,ch,knock).status_code,403)
  self.cat(0,'friends/request',{'username':'testuser1'})
  self.assertEqual(self.send(0,2,ch,knock).status_code,403)
  self.assertEqual(self.cat(0,'friends/2',{'action':'accept'}).status_code,403)
  self.assertEqual(self.cat(2,'friends/1',{'action':'accept'}).status_code,404)
  self.assertEqual(self.cat(1,'friends/1',{'action':'accept'}).status_code,200)
  self.assertEqual(self.send(0,2,ch,knock).status_code,200)
  self.assertEqual(self.poll(2)['events'],[])
  events=self.poll(1)['events'];self.assertEqual(len(events),1);self.assertEqual(events[0]['sender'],1)
  self.assertEqual(self.poll(1)['events'][0]['id'],events[0]['id'])
  self.assertEqual(self.poll(1,after=events[0]['id'])['events'],[])
  self.assertEqual(self.send(1,1,ch,{'welcome':{}}).status_code,200)
  self.assertEqual(self.cat(1,'friends/1',{'action':'remove'}).status_code,200)
  self.assertEqual(self.poll(0)['events'],[]);self.assertEqual(self.poll(0)['active_channels'],[])
  self.assertEqual(self.send(0,2,ch,knock).status_code,403)
 def test_closing_payload_order_and_channel_ownership(self):
  self.accept();self.accept(0,2);ch=str(uuid.uuid4())
  self.assertEqual(self.send(0,2,ch,{'knock':{}}).status_code,200)
  self.assertEqual(self.send(2,1,ch,{'enter':{}}).status_code,403)
  self.assertEqual(self.send(0,2,ch,{'bye':{}},True).status_code,200)
  result=self.poll(1);self.assertEqual([json.loads(e['message']) for e in result['events']],[{'knock':{}},{'bye':{}}]);self.assertTrue(result['events'][-1]['closing']);self.assertIn(ch,result['active_channels'])
  result=self.poll(1,after=result['events'][-1]['id']);self.assertNotIn(ch,result['active_channels'])
  self.assertEqual(self.send(0,2,ch,{'enter':{}}).status_code,409)
 def test_arena_challenge_relay(self):
  self.accept()
  # 两边都没自报 arena：战书开不了新互动，名片上也不认得八角笼
  friend=self.poll(0)['friends'][0];self.assertFalse(friend['arena']);self.assertIsNone(friend['power'])
  self.assertEqual(self.send(0,2,None,{'challenge':{'profile':{},'from':'device000'}}).status_code,409)
  self.poll(0,arena=True,power=42)
  self.assertEqual(self.send(0,2,None,{'challenge':{'profile':{},'from':'device000'}}).status_code,409)
  self.poll(1,arena=True,power=7)
  friend=self.poll(0,arena=True,power=42)['friends'][0];self.assertTrue(friend['arena']);self.assertEqual(friend['power'],7)
  ch=str(uuid.uuid4())
  self.assertEqual(self.send(0,2,ch,{'challenge':{'profile':{},'from':'device000'}}).status_code,200)
  self.assertEqual(self.send(1,1,ch,{'duel':{'profile':{},'seed':1,'challengerWins':True,'injuries':[]}},True).status_code,200)
  self.assertEqual([list(json.loads(e['message'])) for e in self.poll(1)['events']],[['challenge']])
  result=self.poll(0,arena=True);self.assertEqual([list(json.loads(e['message'])) for e in result['events']],[['duel']]);self.assertTrue(result['events'][0]['closing'])
  # 不认得八角笼的客户端不再报战斗力；格式不对的拒掉
  self.poll(1,arena=False,power=7);self.assertIsNone(self.poll(0,arena=True)['friends'][0]['power'])
  for bad in (dict(arena='1'),dict(arena=True,power=0),dict(arena=True,power=101),dict(arena=True,power='9')):
   r=self.cat(0,'poll',dict(peer_id='device000',name='猫0',door='open',version=8,enabled=True,after=0,**bad));self.assertEqual(r.status_code,400,bad)
  # 不合群照样挡战书
  self.poll(1,arena=True,door='antisocial');self.assertEqual(self.send(0,2,None,{'challenge':{'profile':{},'from':'device000'}}).status_code,409)
 def test_claw_grab_relay(self):
  self.accept()
  grab={'grab':{'profile':{},'from':'device000'}}
  # 两边都没自报 claw：飞爪开不了新互动；grabbed 也不能开头
  self.assertFalse(self.poll(0)['friends'][0]['claw'])
  self.assertEqual(self.send(0,2,None,grab).status_code,409)
  self.poll(0,claw=True)
  self.assertEqual(self.send(0,2,None,grab).status_code,409)
  self.poll(1,claw=True)
  self.assertTrue(self.poll(0,claw=True)['friends'][0]['claw'])
  self.assertEqual(self.send(0,2,None,{'grabbed':{'profile':{}}}).status_code,409)
  # 抓走以后按普通串门走：主人家（抓的一方）发 fought / bye，客人（被抓的）照常收
  ch=str(uuid.uuid4())
  self.assertEqual(self.send(0,2,ch,grab).status_code,200)
  self.assertEqual(self.send(1,1,ch,{'grabbed':{'profile':{},'version':8}}).status_code,200)
  self.assertEqual(self.send(0,2,ch,{'fought':{'won':False}}).status_code,200)
  self.assertEqual(self.send(0,2,ch,{'bye':{}},True).status_code,200)
  self.assertEqual([list(json.loads(e['message'])) for e in self.poll(1,claw=True)['events']],[['grab'],['fought'],['bye']])
  self.assertEqual([list(json.loads(e['message'])) for e in self.poll(0,claw=True)['events']],[['grabbed']])
  r=self.cat(0,'poll',dict(peer_id='device000',name='猫0',door='open',version=8,enabled=True,after=0,claw='1'));self.assertEqual(r.status_code,400)
  # 不合群照样挡飞爪
  self.poll(1,claw=True,door='antisocial');self.assertEqual(self.send(0,2,None,grab).status_code,409)
 def test_arena_columns_migrate_old_database(self):
  import tempfile
  from test_chat import module
  with tempfile.TemporaryDirectory() as tmp:
   with sqlite3.connect(str(Path(tmp)/'chat.sqlite3')) as db:
    db.execute("CREATE TABLE cat_devices (token TEXT PRIMARY KEY, user_id INTEGER NOT NULL UNIQUE, expires REAL NOT NULL, seen REAL NOT NULL DEFAULT 0, enabled INTEGER NOT NULL DEFAULT 0, peer_id TEXT NOT NULL DEFAULT '', name TEXT NOT NULL DEFAULT '', door TEXT NOT NULL DEFAULT 'closed', version INTEGER NOT NULL DEFAULT 7)")
    db.execute("INSERT INTO cat_devices(token,user_id,expires) VALUES('old',1,0)")
   module.create_app(dict(self.config,DATA_DIR=tmp))
   with sqlite3.connect(str(Path(tmp)/'chat.sqlite3')) as db:
    self.assertTrue({'arena','power','claw'}<={r[1] for r in db.execute('PRAGMA table_info(cat_devices)')})
    self.assertEqual(db.execute("SELECT arena,power,claw FROM cat_devices WHERE token='old'").fetchone(),(0,None,0))
 def test_offline_disabled_relogin(self):
  self.accept();ch=str(uuid.uuid4());self.send(0,2,ch,{'knock':{}})
  self.poll(1,enabled=False);self.assertEqual(self.poll(0)['active_channels'],[])
  self.assertEqual(self.send(0,2,None,{'knock':{}}).status_code,409)
  self.poll(1)
  old=self.tokens[1]
  r=self.post(self.clients[1],'/api/cat/login',{'username':'testuser1','password':'Independent-pass123!'});self.tokens[1]=r.json['token']
  r=self.clients[1].post('/api/cat/poll',json={},headers=dict(self.headers,Authorization='Bearer '+old));self.assertEqual(r.status_code,401)
  self.assertEqual(self.poll(1)['events'],[])
  self.poll(1,door='antisocial');self.assertEqual(self.send(0,2,None,{'knock':{}}).status_code,409)
  with sqlite3.connect(str(Path(self.tmp.name)/'chat.sqlite3')) as db:db.execute('UPDATE cat_devices SET seen=0 WHERE user_id=2')
  self.assertFalse(self.poll(0)['friends'][0]['online'])
 def test_large_letter_limits_and_auth(self):
  self.accept();ch=str(uuid.uuid4())
  self.assertEqual(self.send(0,2,ch,{'knock':{'image':'a'*400000}}).status_code,200)
  self.assertGreater(len(self.poll(1)['events'][0]['message']),400000)
  self.assertEqual(self.send(0,2,None,{'knock':{'image':'a'*530000}}).status_code,413)
  self.assertEqual(self.send(0,2,ch,{'shell':{'command':'whoami'}}).status_code,400)
  self.assertEqual(self.post(self.clients[0],'/api/messages/2',{'body':'a'*20000}).status_code,413)
  self.assertEqual(self.post(self.clients[0],'/api/cat/poll',{}).status_code,401)
  self.assertEqual(self.clients[0].post('/api/cat/poll',json={},headers=dict(self.headers,Authorization='Bearer '+self.tokens[0],Origin='https://other.example')).status_code,403)

 def test_visibility_directory_opt_in_and_persistence(self):
  self.assertEqual(self.poll(0)['visibility'],'private')
  self.assertEqual(self.poll(0)['directory'],[])
  for i in (0,1):self.assertEqual(self.cat(i,'visibility',{'visibility':'public'}).status_code,200)
  result=self.poll(0)
  self.assertEqual([u['id'] for u in result['directory']],[2])
  self.assertEqual(set(result['directory'][0]),{'id','username','nickname','online'})
  self.assertTrue(result['directory'][0]['online'])
  self.assertEqual(self.poll(2)['directory'],[])
  self.assertEqual(self.send(0,2,message={'knock':{}}).status_code,403)
  self.cat(1,'logout',{})
  result=self.poll(0)['directory']
  self.assertEqual([u['id'] for u in result],[2]);self.assertFalse(result[0]['online'])
  r=self.post(self.clients[1],'/api/cat/login',{'username':'testuser1','password':'Independent-pass123!'})
  self.tokens[1]=r.json['token']
  self.assertEqual(self.poll(1)['visibility'],'public')
  self.assertEqual(self.cat(1,'visibility',{'visibility':'private'}).status_code,200)
  self.assertEqual(self.poll(0)['directory'],[])
  self.assertEqual(self.poll(1)['directory'],[])
  self.assertEqual(self.cat(0,'visibility',{'visibility':'invalid'}).status_code,400)
  self.assertEqual(self.post(self.clients[0],'/api/cat/visibility',{'visibility':'public'}).status_code,401)
 def test_private_friends_and_public_unfriend(self):
  self.accept()
  self.assertTrue(self.poll(0)['friends'][0]['online'])
  self.assertEqual(self.poll(0)['directory'],[])
  for i in (0,1):self.cat(i,'visibility',{'visibility':'public'})
  ch=str(uuid.uuid4())
  self.assertEqual(self.send(0,2,ch,{'knock':{}}).status_code,200)
  self.cat(1,'visibility',{'visibility':'private'})
  self.assertEqual(self.send(1,1,ch,{'welcome':{}}).status_code,200)
  self.cat(1,'visibility',{'visibility':'public'})
  self.assertEqual(self.cat(1,'friends/1',{'action':'remove'}).status_code,200)
  r=self.poll(0);self.assertEqual(r['friends'],[]);self.assertEqual(r['events'],[])
  self.assertEqual([u['id'] for u in r['directory']],[2])
  self.assertEqual(self.send(0,2,ch,{'enter':{}}).status_code,403)
  self.accept()
  self.assertTrue(self.poll(0)['friends'][0]['online'])

if __name__=='__main__':unittest.main(verbosity=2)
