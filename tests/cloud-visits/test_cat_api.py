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

 def test_room_chat_relay_and_membership(self):
  self.accept();self.accept(0,2)
  channels=[str(uuid.uuid4()),str(uuid.uuid4())]
  for guest,ch in zip((1,2),channels):
   self.assertEqual(self.send(guest,1,ch,{'chatPing':{}}).status_code,409)
   self.assertEqual(self.send(guest,1,ch,{'knock':{'profile':{'name':'访客'},'version':8,'style':'chat-room-v1'}}).status_code,200)
   self.assertEqual(self.send(0,guest+1,ch,{'welcome':{}}).status_code,200)
   self.assertEqual(self.send(guest,1,ch,{'enter':{}}).status_code,200)
  state={'chatState':{'_0':{'roomID':str(uuid.uuid4()),'entries':[{'text':'一起唠嗑 👋'}]}}}
  for guest,ch in zip((1,2),channels):
   self.assertEqual(self.send(0,guest+1,ch,state).status_code,200)
   self.assertEqual(json.loads(self.poll(guest)['events'][-1]['message']),state)
   for payload in ({'chatSay':{'id':str(uuid.uuid4()),'text':'你好'}},{'chatPing':{}},{'chatRejected':{'id':str(uuid.uuid4()),'reason':'慢一点'}}):
    self.assertEqual(self.send(guest,1,ch,payload).status_code,200)
  self.assertEqual(self.send(2,1,channels[0],{'chatSay':{'text':'冒充'}}).status_code,403)
  self.cat(1,'friends/1',{'action':'remove'})
  self.assertEqual(self.send(1,1,channels[0],{'chatSay':{'text':'已解除好友'}}).status_code,403)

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
