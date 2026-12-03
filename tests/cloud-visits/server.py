"""Isolated relay fixtures for the Swift integration test; never uses production data."""
import signal
import sys
import tempfile
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'server/xiaoju'))
from app import create_app
from waitress import create_server

def stop(_signal, _frame):
    raise SystemExit(0)

signal.signal(signal.SIGTERM, stop)
with tempfile.TemporaryDirectory(prefix='coolcat-relay-') as directory:
    app = create_app(dict(DATA_DIR=directory, SECURE_COOKIES=False, PUBLIC_ORIGIN='http://127.0.0.1'))
    for username in ('alice', 'bobby'):
        response = app.test_client().post('/api/register', json=dict(username=username,
            nickname=username, password='local-test-password', invitation=app.config['INVITATION']),
            headers={'X-Chat-Request': '1'})
        assert response.status_code == 200, response.json
    server = create_server(app, host='127.0.0.1', port=0, threads=8, max_request_body_size=600000)
    Path(sys.argv[1]).write_text('http://127.0.0.1:' + str(server.effective_port))
    try:
        server.run()
    finally:
        server.close()
