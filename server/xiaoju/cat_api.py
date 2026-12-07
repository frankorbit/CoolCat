"""Authenticated, friend-only CoolCat relay. No access to desktop files or commands."""
import hashlib
import json
import re
import secrets
import time
from functools import wraps
from flask import g, jsonify, request
from werkzeug.security import check_password_hash


def install_cat_api(app, database, error, payload, limited, public_user):
    with database() as db:
        db.executescript('''
        CREATE TABLE IF NOT EXISTS cat_devices (
          token TEXT PRIMARY KEY, user_id INTEGER NOT NULL UNIQUE REFERENCES users(id),
          expires REAL NOT NULL, seen REAL NOT NULL DEFAULT 0, enabled INTEGER NOT NULL DEFAULT 0,
          peer_id TEXT NOT NULL DEFAULT '', name TEXT NOT NULL DEFAULT '',
          door TEXT NOT NULL DEFAULT 'closed', version INTEGER NOT NULL DEFAULT 7);
        CREATE TABLE IF NOT EXISTS cat_friends (
          low_id INTEGER NOT NULL REFERENCES users(id), high_id INTEGER NOT NULL REFERENCES users(id),
          requester INTEGER NOT NULL, status TEXT NOT NULL, created REAL NOT NULL,
          PRIMARY KEY(low_id,high_id));
        CREATE TABLE IF NOT EXISTS cat_profiles (
          user_id INTEGER PRIMARY KEY REFERENCES users(id),
          visibility TEXT NOT NULL DEFAULT 'private' CHECK(visibility IN ('private','public')));
        CREATE TABLE IF NOT EXISTS cat_links (
          id TEXT PRIMARY KEY, a TEXT NOT NULL, b TEXT NOT NULL, created REAL NOT NULL, closed INTEGER NOT NULL DEFAULT 0);
        CREATE TABLE IF NOT EXISTS cat_events (
          id INTEGER PRIMARY KEY AUTOINCREMENT, recipient TEXT NOT NULL, sender TEXT NOT NULL,
          link_id TEXT NOT NULL, message TEXT, closing INTEGER NOT NULL, created REAL NOT NULL);
        CREATE INDEX IF NOT EXISTS cat_inbox ON cat_events(recipient,id);
        ''')
        # 约架（八角笼）、机械飞爪：客户端自报认不认得战书 / 飞爪、战斗力。老库补列
        columns = {r[1] for r in db.execute('PRAGMA table_info(cat_devices)')}
        if 'arena' not in columns:
            db.execute('ALTER TABLE cat_devices ADD COLUMN arena INTEGER NOT NULL DEFAULT 0')
        if 'power' not in columns:
            db.execute('ALTER TABLE cat_devices ADD COLUMN power INTEGER')
        if 'claw' not in columns:
            db.execute('ALTER TABLE cat_devices ADD COLUMN claw INTEGER NOT NULL DEFAULT 0')

    def cleanup(db):
        now = time.time()
        db.execute('DELETE FROM cat_events WHERE created<?', (now-120,))
        db.execute('DELETE FROM cat_links WHERE created<? OR a NOT IN (SELECT token FROM cat_devices WHERE expires>?) OR b NOT IN (SELECT token FROM cat_devices WHERE expires>?)', (now-3600, now, now))
        db.execute('DELETE FROM cat_devices WHERE expires<?', (now,))

    def cat_auth(fn):
        @wraps(fn)
        def inner(*args, **kwargs):
            token = request.headers.get('Authorization', '')
            if not token.startswith('Bearer ') or len(token)>160:
                return error('请登录小聚账号', 401)
            key = hashlib.sha256(token[7:].encode()).hexdigest()
            row = database().execute('SELECT d.*,u.username,u.nickname FROM cat_devices d JOIN users u ON u.id=d.user_id WHERE d.token=? AND d.expires>?', (key,time.time())).fetchone()
            if row is None:
                return error('登录已过期，或账号已在另一台 CoolCat 登录',401)
            g.cat = row
            return fn(*args, **kwargs)
        return inner

    def friends(db, a, b):
        row = db.execute('SELECT status FROM cat_friends WHERE low_id=? AND high_id=?', (min(a,b),max(a,b))).fetchone()
        return row is not None and row['status']=='accepted'

    def sever(db, uid, peer=None):
        # Purge both directions, including events queued before a friendship was removed.
        mine = [r[0] for r in db.execute('SELECT token FROM cat_devices WHERE user_id=?',(uid,))]
        for token in mine:
            rows = db.execute('SELECT * FROM cat_links WHERE a=? OR b=?',(token,token)).fetchall()
            for link in rows:
                other = link['b'] if link['a']==token else link['a']
                if peer is not None:
                    owner=db.execute('SELECT user_id FROM cat_devices WHERE token=?',(other,)).fetchone()
                    if owner is not None and owner[0]!=peer: continue
                db.execute('DELETE FROM cat_events WHERE link_id=?',(link['id'],))
                db.execute('UPDATE cat_links SET closed=1 WHERE id=?',(link['id'],))

    @app.post('/api/cat/login')
    def cat_login():
        body=payload();username=str(body.get('username','')).strip().lower()[:24];password=body.get('password','')
        ip=request.headers.get('CF-Connecting-IP',request.remote_addr or 'local')
        if limited('login-ip:'+ip,45,300) or limited('login-user:'+username,15,300):
            return error('登录尝试太频繁，请 5 分钟后再试',429)
        row=database().execute('SELECT * FROM users WHERE username=?',(username,)).fetchone()
        if not isinstance(password,str) or len(password)>128:return error('账号或密码不正确',401)
        valid=check_password_hash(row['password'] if row else 'pbkdf2:sha256:600000$dummySalt$'+'0'*64,password)
        if not row or not valid:return error('账号或密码不正确',401)
        token=secrets.token_urlsafe(32);key=hashlib.sha256(token.encode()).hexdigest()
        with database() as db:
            db.execute('BEGIN IMMEDIATE')
            sever(db,row['id'])
            db.execute('DELETE FROM cat_events WHERE recipient IN (SELECT token FROM cat_devices WHERE user_id=?) OR sender IN (SELECT token FROM cat_devices WHERE user_id=?)',(row['id'],row['id']))
            db.execute('DELETE FROM cat_devices WHERE user_id=?',(row['id'],))
            db.execute('INSERT INTO cat_devices(token,user_id,expires) VALUES(?,?,?)',(key,row['id'],time.time()+30*86400))
            cleanup(db)
        return jsonify(token=token,user=public_user(row))

    @app.post('/api/cat/logout')
    @cat_auth
    def cat_logout():
        with database() as db:
            sever(db,g.cat['user_id'])
            db.execute('DELETE FROM cat_devices WHERE token=?',(g.cat['token'],))
            db.execute('DELETE FROM cat_events WHERE recipient=? OR sender=?',(g.cat['token'],g.cat['token']))
        return jsonify(ok=True)

    @app.post('/api/cat/visibility')
    @cat_auth
    def cat_visibility():
        visibility = payload().get('visibility')
        if visibility not in ('private', 'public'):
            return error('请选择私密或公开')
        with database() as db:
            db.execute('BEGIN IMMEDIATE')
            current = db.execute('SELECT user_id FROM cat_devices WHERE token=? AND expires>?',
                                 (g.cat['token'], time.time())).fetchone()
            if current is None:
                return error('请重新登录小聚账号', 401)
            db.execute("""INSERT INTO cat_profiles(user_id,visibility) VALUES(?,?)
                          ON CONFLICT(user_id) DO UPDATE SET visibility=excluded.visibility""",
                       (current['user_id'], visibility))
        return jsonify(visibility=visibility)

    @app.post('/api/cat/friends/request')
    @cat_auth
    def friend_request():
        username=payload().get('username')
        if not isinstance(username,str) or not re.fullmatch(r'[a-z0-9_]{3,24}',username.strip().lower()):return error('请输入完整的小聚账号')
        if limited('cat-friend:'+str(g.cat['user_id']),20,3600):return error('申请过于频繁，请稍后重试',429)
        with database() as db:
            db.execute('BEGIN IMMEDIATE')
            other=db.execute('SELECT id FROM users WHERE username=?',(username.strip().lower(),)).fetchone()
            if not other:return error('没有找到这个账号',404)
            uid=g.cat['user_id'];peer=other[0]
            if peer==uid:return error('不能添加自己')
            a,b=sorted((uid,peer))
            existing=db.execute('SELECT * FROM cat_friends WHERE low_id=? AND high_id=?',(a,b)).fetchone()
            if existing:return error('已是好友或已有待处理的申请',409)
            db.execute('INSERT INTO cat_friends VALUES(?,?,?,?,?)',(a,b,uid,'pending',time.time()))
        return jsonify(ok=True),201

    @app.post('/api/cat/friends/<int:peer>')
    @cat_auth
    def friend_action(peer):
        action=payload().get('action');uid=g.cat['user_id'];a,b=sorted((uid,peer))
        if action not in ('accept','remove'):return error('操作不正确')
        with database() as db:
            db.execute('BEGIN IMMEDIATE')
            row=db.execute('SELECT * FROM cat_friends WHERE low_id=? AND high_id=?',(a,b)).fetchone()
            if not row:return error('申请或好友已不存在',404)
            if action=='accept':
                if row['status']!='pending' or row['requester']==uid:return error('只能同意对方发来的申请',403)
                db.execute("UPDATE cat_friends SET status='accepted' WHERE low_id=? AND high_id=?",(a,b))
            else:
                sever(db,uid,peer)
                db.execute('DELETE FROM cat_friends WHERE low_id=? AND high_id=?',(a,b))
        return jsonify(ok=True)

    @app.post('/api/cat/poll')
    @cat_auth
    def poll():
        body=payload();uid=g.cat['user_id'];key=g.cat['token'];now=time.time()
        peer_id=body.get('peer_id','');name=body.get('name','');door=body.get('door','closed');version=body.get('version',7);after=body.get('after',0);enabled=body.get('enabled',False)
        arena=body.get('arena',False);power=body.get('power');claw=body.get('claw',False)
        if not isinstance(peer_id,str) or not re.fullmatch(r'[a-zA-Z0-9_-]{8,64}',peer_id):return error('设备标识不正确')
        if not isinstance(name,str) or len(name)>40 or door not in ('open','closed','antisocial') or type(version) is not int or not 1<=version<=100:return error('猫咪信息不正确')
        if type(after) is not int or not 0<=after<=9223372036854775807 or type(enabled) is not bool:return error('同步参数不正确')
        if type(arena) is not bool or type(claw) is not bool or (power is not None and (type(power) is not int or not 1<=power<=100)):return error('猫咪信息不正确')
        with database() as db:
            db.execute('BEGIN IMMEDIATE')
            current=db.execute('SELECT * FROM cat_devices WHERE token=?',(key,)).fetchone()
            if current is None:return error('请重新登录小聚账号',401)
            if current['peer_id'] and (current['peer_id']!=peer_id or not enabled):
                sever(db,uid)
                db.execute('DELETE FROM cat_events WHERE recipient=?',(key,))
            db.execute('UPDATE cat_devices SET seen=?,enabled=?,peer_id=?,name=?,door=?,version=?,arena=?,power=?,claw=? WHERE token=?',(now,int(enabled),peer_id,name,door,version,int(arena),power if arena else None,int(claw),key))
            cleanup(db)
            db.execute('DELETE FROM cat_events WHERE recipient=? AND id<=?',(key,after))
            rows=db.execute('''SELECT f.*,u.id,u.username,u.nickname,d.peer_id,d.name,d.door,d.version,d.arena,d.power,d.claw,d.seen,d.enabled,d.expires
              FROM cat_friends f JOIN users u ON u.id=CASE WHEN f.low_id=? THEN f.high_id ELSE f.low_id END
              LEFT JOIN cat_devices d ON d.user_id=u.id WHERE f.low_id=? OR f.high_id=? ORDER BY u.username''',(uid,uid,uid)).fetchall()
            contacts=[];allowed=set()
            for r in rows:
                online=r['status']=='accepted' and bool(r['enabled']) and r['seen']>now-35 and r['expires']>now
                contacts.append(dict(id=r['id'],username=r['username'],nickname=r['nickname'],status=r['status'],incoming=r['requester']!=uid,online=bool(online),peer_id=r['peer_id'] or '',name=r['name'] or r['nickname'],door=r['door'] or 'closed',version=r['version'] or 7,arena=bool(r['arena']),power=r['power'],claw=bool(r['claw'])))
                if online:allowed.add(r['id'])
            profile = db.execute('SELECT visibility FROM cat_profiles WHERE user_id=?', (uid,)).fetchone()
            visibility = profile['visibility'] if profile else 'private'
            directory = []
            if visibility == 'public':
                # Discovery is opt-in and independent of friendship. Never expose relay/device IDs.
                for r in db.execute("""SELECT u.id,u.username,u.nickname,d.seen,d.expires
                      FROM users u JOIN cat_profiles p ON p.user_id=u.id
                      LEFT JOIN cat_devices d ON d.user_id=u.id
                      WHERE p.visibility='public' AND u.id<>? ORDER BY u.username""", (uid,)):
                    online = r['seen'] is not None and r['seen'] > now-35 and r['expires'] > now
                    directory.append(dict(id=r['id'], username=r['username'], nickname=r['nickname'], online=bool(online)))
            events=[];size=0
            for r in db.execute('''SELECT e.*,d.user_id,d.peer_id,d.name FROM cat_events e JOIN cat_devices d ON d.token=e.sender WHERE e.recipient=? AND e.id>? ORDER BY e.id LIMIT 64''',(key,after)):
                if r['user_id'] not in allowed:continue
                n=len((r['message'] or '').encode())
                if events and size+n>600000:break
                events.append(dict(id=r['id'],sender=r['user_id'],peer_id=r['peer_id'],name=r['name'],channel=r['link_id'],message=r['message'],closing=bool(r['closing'])))
                size+=n
            active=[r[0] for r in db.execute('''SELECT l.id FROM cat_links l JOIN cat_devices d ON d.token=CASE WHEN l.a=? THEN l.b ELSE l.a END WHERE (l.a=? OR l.b=?) AND l.closed=0 AND d.seen>? AND d.enabled=1 AND d.expires>?''',(key,key,key,now-35,now))]
            active.extend(r[0] for r in db.execute('SELECT DISTINCT link_id FROM cat_events WHERE recipient=? AND id>?',(key,after)))
        return jsonify(user=dict(id=uid,username=g.cat['username'],nickname=g.cat['nickname']),friends=contacts,events=events,active_channels=active,visibility=visibility,directory=directory)

    @app.post('/api/cat/send')
    @cat_auth
    def cat_send():
        body=payload();uid=g.cat['user_id'];key=g.cat['token'];peer=body.get('peer');channel=body.get('channel');message=body.get('message');closing=body.get('closing',False)
        if type(peer) is not int or not isinstance(channel,str) or not re.fullmatch(r'[a-zA-Z0-9-]{32,64}',channel) or type(closing) is not bool:return error('转发参数不正确')
        parsed=None
        if message is not None:
            if not isinstance(message,str) or len(message.encode())>512*1024:return error('互动内容过大',413)
            try:parsed=json.loads(message)
            except (ValueError,TypeError):return error('互动内容格式不正确')
            allowed={'knock','welcome','answering','busy','enter','recall','read','happened','fought','bye','challenge','duel','grab','grabbed'}
            if not isinstance(parsed,dict) or len(parsed)!=1 or not set(parsed)<=allowed or not isinstance(next(iter(parsed.values())),dict):return error('互动类型不支持')
        elif not closing:return error('缺少互动内容')
        if limited('cat-send:'+str(uid),240,60):return error('互动过于频繁',429)
        with database() as db:
            db.execute('BEGIN IMMEDIATE')
            current=db.execute('SELECT * FROM cat_devices WHERE token=? AND expires>?',(key,time.time())).fetchone()
            if current is None:return error('请重新登录小聚账号',401)
            if not friends(db,uid,peer):return error('只有双方同意的好友可以互动',403)
            target=db.execute('SELECT * FROM cat_devices WHERE user_id=? AND expires>? AND seen>? AND enabled=1',(peer,time.time(),time.time()-35)).fetchone()
            if not target or not current['enabled'] or current['seen']<time.time()-35:return error('好友离线或未开启串门',409)
            link=db.execute('SELECT * FROM cat_links WHERE id=?',(channel,)).fetchone()
            if link:
                if {link['a'],link['b']}!={key,target['token']}:return error('不属于这次互动',403)
                if link['closed']:return error('这次互动已结束',409)
            else:
                # 新互动只能由敲门、下战书或放飞爪开头；战书 / 飞爪只发给自报认得的客户端
                if parsed is None or not {'knock','challenge','grab'}&set(parsed):return error('请先发起串门',409)
                if 'challenge' in parsed and not (target['arena'] and current['arena']):return error('对方版本太旧，接不了战书',409)
                if 'grab' in parsed and not (target['claw'] and current['claw']):return error('对方版本太旧，飞爪抓不走',409)
                if target['door']=='antisocial' or current['door']=='antisocial':return error('当前不接待串门',409)
                count=db.execute('SELECT COUNT(*) FROM cat_links WHERE (a=? OR b=?) AND closed=0 AND created>?',(key,key,time.time()-3600)).fetchone()[0]
                if count>=8:return error('同时进行的互动太多',429)
                db.execute('INSERT INTO cat_links VALUES(?,?,?,?,0)',(channel,key,target['token'],time.time()))
            queued=db.execute('SELECT COUNT(*),COALESCE(SUM(LENGTH(CAST(message AS BLOB))),0) FROM cat_events WHERE recipient=?',(target['token'],)).fetchone()
            if queued[0]>=64 or queued[1]+len((message or '').encode())>2*1024*1024:return error('好友暂时无法接收更多互动',429)
            db.execute('INSERT INTO cat_events(recipient,sender,link_id,message,closing,created) VALUES(?,?,?,?,?,?)',(target['token'],key,channel,message,int(closing),time.time()))
            if closing:db.execute('UPDATE cat_links SET closed=1 WHERE id=?',(channel,))
        return jsonify(ok=True)
