import importlib.util, tempfile, unittest, sqlite3, sys
from pathlib import Path
SERVER=Path(__file__).resolve().parents[2]/'server/xiaoju'
sys.path.insert(0,str(SERVER))
spec=importlib.util.spec_from_file_location('chat',SERVER/'app.py')
module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
class ChatTests(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory();self.config=dict(TESTING=True,DATA_DIR=self.tmp.name,SECURE_COOKIES=False,PUBLIC_ORIGIN='http://127.0.0.1:8765');self.app=module.create_app(self.config);self.clients=[self.app.test_client() for _ in range(3)]
  self.headers={'X-Chat-Request':'1','Origin':'http://127.0.0.1:8765'}
  for i,c in enumerate(self.clients):
   r=self.post(c,'/api/register',dict(username='testuser'+str(i),nickname='朋友'+str(i),password='Independent-pass123!',invitation=self.app.config['INVITATION']));self.assertEqual(r.status_code,200)
 def tearDown(self): self.tmp.cleanup()
 def post(self,c,url,data):return c.post(url,json=data,headers=self.headers)
 def test_private_messages_unread_dedup(self):
  a,b,c=self.clients;r=self.post(a,'/api/messages/2',{'body':'你好 <script>alert(1)</script>','client_id':'test-message-0001'});self.assertEqual(r.status_code,201);mid=r.json['id']
  self.assertEqual(self.post(a,'/api/messages/2',{'body':'你好 <script>alert(1)</script>','client_id':'test-message-0001'}).json['id'],mid)
  self.assertEqual(len(a.get('/api/messages/2').json['messages']),1);self.assertEqual(len(b.get('/api/messages/1').json['messages']),1)
  self.assertEqual(c.get('/api/messages/1').json['messages'],[]);self.assertEqual(c.get('/api/messages/2').json['messages'],[])
  self.assertEqual(next(u for u in b.get('/api/users').json['users'] if u['id']==1)['unread'],1)
  self.assertEqual(self.post(b,'/api/read/1',{'last_id':mid}).status_code,200)
  self.assertEqual(next(u for u in b.get('/api/users').json['users'] if u['id']==1)['unread'],0)
  self.assertEqual(self.post(a,'/api/messages/3',{'body':'different','client_id':'test-message-0001'}).status_code,409)
 def test_auth_csrf_validation(self):
  a=self.clients[0];anonymous=self.app.test_client();self.assertEqual(anonymous.get('/api/users').status_code,401)
  self.assertEqual(a.post('/api/logout',json={}).status_code,403)
  self.assertEqual(a.post('/api/logout',json={},headers={'X-Chat-Request':'1','Origin':'https://evil.example'}).status_code,403)
  self.assertEqual(self.post(a,'/api/messages/2',{'body':'x'*2001,'client_id':'message-long'}).status_code,400)
  self.assertEqual(self.post(a,'/api/messages/999',{'body':'hi','client_id':'message-unknown'}).status_code,404)
  self.post(a,'/api/logout',{});self.assertEqual(a.get('/api/me').status_code,401)
  self.assertEqual(self.post(a,'/api/login',{'username':'testuser0','password':'wrong'}).status_code,401)
  self.assertEqual(self.post(a,'/api/login',{'username':'testuser0','password':'Independent-pass123!'}).status_code,200)
 def test_persistence_and_pagination(self):
  a,b,_=self.clients
  with sqlite3.connect(str(Path(self.tmp.name)/'chat.sqlite3')) as db:
   for i in range(125):db.execute('INSERT INTO messages(sender,recipient,body,created,client_id) VALUES(1,2,?,1700000000,?)',(str(i),'message-'+str(i)))
  first=b.get('/api/messages/1').json;self.assertEqual(len(first['messages']),100);self.assertTrue(first['has_more']);self.assertEqual(first['messages'][0]['body'],'25')
  older=b.get('/api/messages/1?before='+str(first['messages'][0]['id'])).json;self.assertEqual(len(older['messages']),25);self.assertFalse(older['has_more'])
  fresh=module.create_app(self.config).test_client();self.post(fresh,'/api/login',{'username':'testuser0','password':'Independent-pass123!'});self.assertEqual(len(fresh.get('/api/messages/2').json['messages']),100)
 def test_pages(self):
  c=self.app.test_client();self.assertEqual(c.get("/").status_code,200);self.assertEqual(c.get("/static/app.js").status_code,200);self.assertEqual(c.get("/static/style.css").status_code,200)
 def test_password_hash_and_cookie(self):
  with sqlite3.connect(str(Path(self.tmp.name)/'chat.sqlite3')) as db:
   saved=db.execute('SELECT password FROM users LIMIT 1').fetchone()[0];self.assertNotIn('Independent-pass123',saved);self.assertTrue(saved.startswith('pbkdf2:sha256:600000'))
  production=module.create_app(dict(self.config,SECURE_COOKIES=True));c=production.test_client();r=self.post(c,'/api/login',{'username':'testuser0','password':'Independent-pass123!'});cookie=r.headers['Set-Cookie'];self.assertIn('Secure',cookie);self.assertIn('HttpOnly',cookie);self.assertIn('SameSite=Lax',cookie)
if __name__=='__main__':unittest.main(verbosity=2)
