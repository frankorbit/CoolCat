"""小聚: invitation-only, account-based private chat."""
import hashlib
import hmac
import json
import os
from pathlib import Path
import re
import secrets
import sqlite3
import time
from functools import wraps
from flask import Flask, g, jsonify, render_template, request
from werkzeug.security import generate_password_hash, check_password_hash

ROOT = Path(__file__).resolve().parent

def create_app(test_config=None):
    app = Flask(__name__, root_path=str(ROOT))
    config_path = ROOT / 'config.json'
    settings = json.loads(config_path.read_text()) if config_path.exists() else {}
    app.config.update(MAX_CONTENT_LENGTH=600000, DATA_DIR=str(ROOT / 'data'),
                      PUBLIC_ORIGIN=settings.get('public_origin', 'https://mingbai.ggff.net'),
                      SECURE_COOKIES=True, TESTING=False)
    if test_config:
        app.config.update(test_config)
    data = Path(app.config['DATA_DIR'])
    data.mkdir(mode=0o700, parents=True, exist_ok=True)
    invitation_file = data / 'invitation.txt'
    if not invitation_file.exists():
        invitation_file.write_text(secrets.token_urlsafe(15))
        invitation_file.chmod(0o600)
    invitation = invitation_file.read_text().strip()
    app.config['INVITATION'] = invitation
    db_path = data / 'chat.sqlite3'
    with sqlite3.connect(str(db_path)) as db:
        db.executescript('''
        PRAGMA journal_mode=WAL;
        CREATE TABLE IF NOT EXISTS users (
          id INTEGER PRIMARY KEY, username TEXT NOT NULL UNIQUE,
          nickname TEXT NOT NULL, password TEXT NOT NULL, created REAL NOT NULL,
          seen REAL NOT NULL DEFAULT 0);
        CREATE TABLE IF NOT EXISTS sessions (
          token TEXT PRIMARY KEY, user_id INTEGER NOT NULL REFERENCES users(id), expires REAL NOT NULL);
        CREATE TABLE IF NOT EXISTS messages (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          sender INTEGER NOT NULL REFERENCES users(id), recipient INTEGER NOT NULL REFERENCES users(id),
          body TEXT NOT NULL, created REAL NOT NULL, client_id TEXT NOT NULL,
          UNIQUE(sender,client_id));
        CREATE INDEX IF NOT EXISTS msg_pair ON messages(sender,recipient,id);
        CREATE INDEX IF NOT EXISTS msg_recipient ON messages(recipient,sender,id);
        CREATE TABLE IF NOT EXISTS reads (
          user_id INTEGER NOT NULL, peer_id INTEGER NOT NULL, last_id INTEGER NOT NULL DEFAULT 0,
          PRIMARY KEY(user_id,peer_id));
        CREATE TABLE IF NOT EXISTS limits (key TEXT PRIMARY KEY, count INTEGER NOT NULL, expires REAL NOT NULL);
        ''')
    db_path.chmod(0o600)

    def database():
        if 'db' not in g:
            g.db = sqlite3.connect(str(db_path), timeout=10)
            g.db.row_factory = sqlite3.Row
            g.db.execute('PRAGMA foreign_keys=ON')
        return g.db

    @app.teardown_appcontext
    def close_db(_error):
        if 'db' in g:
            g.db.close()

    def error(message, status=400):
        return jsonify(error=message), status

    @app.before_request
    def guard():
        # Production listens on loopback behind Cloudflare Tunnel. Direct public HTTP is never used.
        request.max_content_length = 600000 if request.path == '/api/cat/send' else 16384
        if request.method == 'POST':
            if not request.is_json or request.headers.get('X-Chat-Request') != '1':
                return error('请求格式不正确', 403)
            origin = request.headers.get('Origin')
            if origin and origin != app.config['PUBLIC_ORIGIN']:
                return error('请求来源不正确', 403)

    @app.after_request
    def headers(response):
        response.headers['Cache-Control'] = 'no-store'
        response.headers['X-Content-Type-Options'] = 'nosniff'
        response.headers['Referrer-Policy'] = 'no-referrer'
        response.headers['X-Frame-Options'] = 'DENY'
        response.headers['Content-Security-Policy'] = "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'"
        response.headers['Permissions-Policy'] = 'camera=(), microphone=(), geolocation=()'
        if app.config['SECURE_COOKIES']:
            response.headers['Strict-Transport-Security'] = 'max-age=31536000'
        return response

    def payload():
        value = request.get_json(silent=True)
        return value if isinstance(value, dict) else {}

    def session_hash():
        return hashlib.sha256(request.cookies.get('chat_session', '').encode()).hexdigest()

    def authenticated(fn):
        @wraps(fn)
        def wrapped(*args, **kwargs):
            row = database().execute('SELECT u.* FROM sessions s JOIN users u ON u.id=s.user_id WHERE s.token=? AND s.expires>?',
                                     (session_hash(), time.time())).fetchone()
            if row is None:
                return error('请先登录', 401)
            g.user = row
            return fn(*args, **kwargs)
        return wrapped

    def limited(key, count, seconds):
        db = database()
        now = time.time()
        with db:
            db.execute('DELETE FROM limits WHERE expires < ?', (now,))
            db.execute('INSERT INTO limits(key,count,expires) VALUES(?,1,?) ON CONFLICT(key) DO UPDATE SET count=count+1', (key, now+seconds))
            result = db.execute('SELECT count FROM limits WHERE key=?', (key,)).fetchone()[0]
        return result > count

    def public_user(row):
        return {key: row[key] for key in ('id', 'username', 'nickname')}

    def login_user(row):
        token = secrets.token_urlsafe(32)
        with database() as db:
            db.execute('DELETE FROM sessions WHERE expires < ?', (time.time(),))
            db.execute('INSERT INTO sessions VALUES(?,?,?)', (hashlib.sha256(token.encode()).hexdigest(), row['id'], time.time()+604800))
        response = jsonify(user=public_user(row))
        response.set_cookie('chat_session', token, max_age=604800, httponly=True,
                            secure=app.config['SECURE_COOKIES'], samesite='Lax')
        return response

    @app.get('/')
    def index():
        return render_template('index.html')

    @app.get('/healthz')
    def health():
        return jsonify(ok=True)

    @app.post('/api/register')
    def register():
        body = payload()
        ip = request.headers.get('CF-Connecting-IP', request.remote_addr or 'local')
        if limited('register:'+ip, 8, 3600):
            return error('注册尝试太频繁，请一小时后再试', 429)
        username = str(body.get('username', '')).strip().lower()
        nickname = str(body.get('nickname', '')).strip()
        password = body.get('password', '')
        if not hmac.compare_digest(str(body.get('invitation', '')).strip(), invitation):
            return error('邀请码不正确，请向邀请你的朋友确认')
        if not re.fullmatch(r'[a-z0-9_]{3,24}', username):
            return error('账号请使用 3–24 位英文字母、数字或下划线')
        if not 1 <= len(nickname) <= 20:
            return error('昵称需为 1–20 个字符')
        if not isinstance(password, str) or not 10 <= len(password) <= 128:
            return error('密码需为 10–128 个字符')
        hashed = generate_password_hash(password, method='pbkdf2:sha256:600000')
        try:
            with database() as db:
                if db.execute('SELECT COUNT(*) FROM users').fetchone()[0] >= 200:
                    return error('当前注册人数已达到上限', 403)
                cursor = db.execute('INSERT INTO users(username,nickname,password,created) VALUES(?,?,?,?)',
                                    (username,nickname,hashed,time.time()))
                row = db.execute('SELECT * FROM users WHERE id=?', (cursor.lastrowid,)).fetchone()
        except sqlite3.IntegrityError:
            return error('这个账号已经有人使用了', 409)
        return login_user(row)

    @app.post('/api/login')
    def login():
        body = payload()
        username = str(body.get('username', '')).strip().lower()[:24]
        password = body.get('password', '')
        ip = request.headers.get('CF-Connecting-IP', request.remote_addr or 'local')
        if limited('login-ip:'+ip, 45, 300) or limited('login-user:'+username, 15, 300):
            return error('登录尝试太频繁，请 5 分钟后再试', 429)
        row = database().execute('SELECT * FROM users WHERE username=?', (username,)).fetchone()
        if not isinstance(password, str) or len(password) > 128:
            return error('账号或密码不正确', 401)
        dummy = 'pbkdf2:sha256:600000$dummySalt$' + '0'*64
        valid = check_password_hash(row['password'] if row else dummy, password)
        if not row or not valid:
            return error('账号或密码不正确', 401)
        return login_user(row)

    @app.post('/api/logout')
    def logout():
        with database() as db:
            db.execute('DELETE FROM sessions WHERE token=?', (session_hash(),))
        response = jsonify(ok=True)
        response.delete_cookie('chat_session', secure=app.config['SECURE_COOKIES'], httponly=True, samesite='Lax')
        return response

    @app.get('/api/me')
    @authenticated
    def me():
        return jsonify(user=public_user(g.user))

    @app.get('/api/users')
    @authenticated
    def users():
        uid = g.user['id']
        now = time.time()
        with database() as db:
            db.execute('UPDATE users SET seen=? WHERE id=?', (now, uid))
            rows = db.execute('''SELECT u.id,u.username,u.nickname,u.seen,
                (SELECT COUNT(*) FROM messages m WHERE m.sender=u.id AND m.recipient=?
                 AND m.id>COALESCE((SELECT last_id FROM reads WHERE user_id=? AND peer_id=u.id),0)) unread,
                (SELECT MAX(created) FROM messages m WHERE (m.sender=? AND m.recipient=u.id) OR (m.sender=u.id AND m.recipient=?)) last_message
                FROM users u WHERE id!=? ORDER BY last_message DESC,u.created DESC''', (uid,uid,uid,uid,uid)).fetchall()
        return jsonify(users=[dict(public_user(r), online=now-r['seen']<35, unread=r['unread'], last_message=r['last_message']) for r in rows])

    def peer_exists(peer):
        return peer != g.user['id'] and database().execute('SELECT 1 FROM users WHERE id=?',(peer,)).fetchone() is not None

    @app.get('/api/messages/<int:peer>')
    @authenticated
    def messages(peer):
        if not peer_exists(peer):
            return error('找不到这个朋友', 404)
        try:
            after = min(9223372036854775807, max(0, int(request.args.get('after', 0))))
            before = min(9223372036854775807, max(0, int(request.args.get('before', 0))))
        except ValueError:
            return error('分页参数不正确')
        uid = g.user['id']
        where = '((sender=? AND recipient=?) OR (sender=? AND recipient=?))'
        args = [uid,peer,peer,uid]
        if after:
            where += ' AND id>?'; args.append(after)
        if before:
            where += ' AND id<?'; args.append(before)
        order = 'ASC' if after else 'DESC'
        rows = database().execute('SELECT id,sender,recipient,body,created,client_id FROM messages WHERE '+where+' ORDER BY id '+order+' LIMIT 101',args).fetchall()
        more = len(rows)>100
        rows = rows[:100]
        if not after:
            rows = list(reversed(rows))
        return jsonify(messages=[dict(r) for r in rows], has_more=more)

    @app.post('/api/messages/<int:peer>')
    @authenticated
    def send(peer):
        if not peer_exists(peer):
            return error('找不到这个朋友',404)
        value = payload()
        body = value.get('body','')
        client_id = value.get('client_id','')
        if not isinstance(body,str) or not body.strip() or len(body)>2000:
            return error('消息需为 1–2000 个字符')
        if not isinstance(client_id,str) or not re.fullmatch(r'[a-zA-Z0-9_-]{8,80}',client_id):
            return error('消息标识不正确')
        if limited('send:'+str(g.user['id']),60,60):
            return error('消息发得太快了，请稍后重试',429)
        uid = g.user['id']
        with database() as db:
            existing = db.execute('SELECT * FROM messages WHERE sender=? AND client_id=?',(uid,client_id)).fetchone()
            if existing:
                if existing['recipient'] != peer or existing['body'] != body.strip():
                    return error('消息标识冲突',409)
                return jsonify(id=existing['id'])
            cur = db.execute('INSERT INTO messages(sender,recipient,body,created,client_id) VALUES(?,?,?,?,?)',(uid,peer,body.strip(),time.time(),client_id))
        return jsonify(id=cur.lastrowid),201

    @app.post('/api/read/<int:peer>')
    @authenticated
    def read(peer):
        last = payload().get('last_id')
        if type(last) is not int or last<0 or last>9223372036854775807:
            return error('消息标识不正确')
        with database() as db:
            actual = db.execute('SELECT COALESCE(MAX(id),0) FROM messages WHERE sender=? AND recipient=? AND id<=?',(peer,g.user['id'],last)).fetchone()[0]
            db.execute('INSERT INTO reads VALUES(?,?,?) ON CONFLICT(user_id,peer_id) DO UPDATE SET last_id=MAX(last_id,excluded.last_id)',(g.user['id'],peer,actual))
        return jsonify(ok=True)

    @app.errorhandler(413)
    def oversized(_error):
        return error('内容太长了',413)

    @app.errorhandler(500)
    def internal(_error):
        return error('服务暂时遇到问题，请稍后重试',500)

    from cat_api import install_cat_api
    with app.app_context():
        install_cat_api(app, database, error, payload, limited, public_user)

    return app

if __name__ == '__main__':
    from waitress import serve
    app = create_app()
    port = int(os.environ.get('CHAT_PORT', os.environ.get('SERVER_PORT', '25787')))
    host = os.environ.get('CHAT_HOST','127.0.0.1')
    print('XIAOJU READY — '+str(app.config['PUBLIC_ORIGIN']), flush=True)
    print('Registration invitation is saved in data/invitation.txt',flush=True)
    print('Listening on '+host+':'+str(port)+' (Cloudflare Tunnel origin)',flush=True)
    serve(app,host=host,port=port,threads=8,channel_timeout=30,max_request_body_size=600000)
