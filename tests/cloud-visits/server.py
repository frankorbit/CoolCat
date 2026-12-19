"""Disposable PHP + MariaDB fixture. No production configuration or database is used."""
import contextlib
import hashlib
import http.client
import json
import os
from pathlib import Path
import signal
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import zipfile

PHP = Path(__file__).resolve().parents[2] / "server/xiaoju/php"
INVITE = "temporary-test-only"


@contextlib.contextmanager
def running(args, cwd):
    proc = subprocess.Popen(args, cwd=cwd)
    try:
        yield proc
    finally:
        if proc.poll() is None:
            proc.terminate()
        proc.wait(timeout=15)


def local_server(site, port):
    # Test cases change the private fixture configuration between requests.
    return running(["php", "-d", "opcache.enable=0", "-S", f"127.0.0.1:{port}", "-t", "public_html", str(PHP / "router.php")], site)


def call(port, path, body=None):
    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=8)
    try:
        conn.request("POST" if body else "GET", path, json.dumps(body) if body else None,
                     {"Content-Type": "application/json", "X-Chat-Request": "1"})
        response = conn.getresponse()
        if response.status != 200:
            raise RuntimeError(f"{path}: HTTP {response.status}")
        return json.loads(response.read())
    finally:
        conn.close()


def wait_ready(proc, check):
    for _ in range(150):
        if proc.poll() is not None:
            raise RuntimeError(f"{proc.args[0]} exited during startup")
        try:
            if check():
                return
        except (ConnectionRefusedError, FileNotFoundError):
            pass
        time.sleep(0.1)
    raise TimeoutError(proc.args[0])


def run(root, target):
    archive = Path(subprocess.check_output(["sh", "package.sh"], cwd=PHP, env=dict(os.environ, TMPDIR=str(root)), text=True).strip())
    with zipfile.ZipFile(archive) as z:
        z.extractall(root)
    if target == "--http":
        # Exercise the packaged referee exactly as it runs on a host without Node on PATH.
        node = shutil.which("node")
        if not node:
            raise RuntimeError("Node.js is required for the Breaker HTTP tests")
        runtime = root / "xiaoju/runtime"
        runtime.mkdir()
        (runtime / "node").symlink_to(Path(node).resolve())
        subprocess.run(["php", "-r", """
            require 'xiaoju/breaker.php';
            putenv('PATH=');
            $config = [];
            if (breakerNode() !== getcwd().'/xiaoju/runtime/node') exit(1);
            $config['breaker_node'] = false;
            if (breakerNode() !== null) exit(2);
        """], cwd=root, check=True)
    sock = root / "db.sock"
    subprocess.run(["mariadb-install-db", "--no-defaults", f"--datadir={root}/data",
                    "--auth-root-authentication-method=normal"], cwd=root, check=True, stdout=subprocess.DEVNULL)
    with running(["mariadbd", "--no-defaults", f"--datadir={root}/data", f"--socket={sock}",
                  "--pid-file=maria.pid", "--skip-networking"], root) as db:
        wait_ready(db, sock.exists)
        subprocess.run(["mariadb", "--no-defaults", f"--socket={sock}", "-u", "root",
                        "-e", "CREATE DATABASE xiaoju_test CHARACTER SET utf8mb4"], check=True)
        with socket.socket() as local:
            local.bind(("127.0.0.1", 0))
            port = local.getsockname()[1]
        origin = f"http://127.0.0.1:{port}"
        config = dict(origin=origin, dsn=f"mysql:unix_socket={sock};dbname=xiaoju_test;charset=utf8mb4",
                      user="root", password="", invitation_hash=hashlib.sha256(INVITE.encode()).hexdigest())
        (root / "xiaoju/config.php").write_text("<?php return json_decode('" + json.dumps(config) + "', true);")
        with local_server(root, port) as http:
            wait_ready(http, lambda: call(port, "/healthz").get("ok"))
            if target == "--http":
                subprocess.run([sys.executable, str(PHP / "test_http.py")], check=True,
                               env=dict(os.environ, XJ_TEST_SOCKET=str(sock), XJ_TEST_PORT=str(port)))
                return
            for name in ("alice", "bobby"):
                call(port, "/api/register", dict(username=name, nickname=name,
                     password="local-test-password", invitation=INVITE))
            Path(target + ".invite").write_text(INVITE)
            Path(target + ".tmp").write_text(origin)
            os.replace(target + ".tmp", target)
            http.wait()


def stop(*_):
    raise SystemExit(0)


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, stop)
    with tempfile.TemporaryDirectory(prefix="cc-db-", dir="/tmp") as tmp:
        run(Path(tmp), sys.argv[1])
