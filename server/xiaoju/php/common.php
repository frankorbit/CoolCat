<?php
declare(strict_types=1);

function connect(array $config, string $root): PDO {
    $pdo = new PDO($config['dsn'], $config['user'], $config['password'], [
        PDO::ATTR_EMULATE_PREPARES => false,
        PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
        PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
        PDO::ATTR_STRINGIFY_FETCHES => false,
    ]);
    // Only initialize a dedicated empty database. The last row marks completion.
    try {
        $ready = $pdo->query('SELECT COUNT(*) FROM xj_locks WHERE id IN (4,5,6,7,8,9) HAVING COUNT(*)=6')->fetchColumn();
    } catch (PDOException $e) {
        if ($e->getCode() !== '42S02') throw $e;
        $ready = false;
    }
    if (!$ready) {
        foreach (explode(';', file_get_contents($root.'/schema.sql')) as $sql) {
            if (trim($sql) !== '') $pdo->exec($sql);
        }
    }
    return $pdo;
}

function query(string $sql, array $params=[]): PDOStatement {
    global $db;
    $s = $db->prepare($sql);
    $s->execute($params);
    return $s;
}
function row(string $sql, array $params=[]): ?array {
    return query($sql, $params)->fetch() ?: null;
}
function value(string $sql, array $params=[]): mixed {
    return query($sql, $params)->fetchColumn();
}

// Keep registration and relay writes in separate, short InnoDB critical sections.
// In particular, friend removal must not race a send, poll or device replacement.
function lockGroup(int $id): float {
    global $db;
    $db->beginTransaction();
    return (float)value('SELECT cleaned FROM xj_locks WHERE id=? FOR UPDATE', [$id]);
}
function respond(array $data, int $status=200): never {
    global $db;
    $json = json_encode($data, JSON_UNESCAPED_UNICODE | JSON_THROW_ON_ERROR);
    if (isset($db) && $db->inTransaction()) {
        if ($status >= 400) $db->rollBack();
        else $db->commit();
    }
    http_response_code($status);
    header('Content-Type: application/json; charset=utf-8');
    echo $json;
    exit;
}
function fail(string $message, int $status=400): never {
    respond(['error'=>$message], $status);
}
function requestBody(string $method, string $path, string $origin): array {
    if ($method !== 'POST') return [];
    if (strtolower(trim(explode(';', $_SERVER['CONTENT_TYPE'] ?? '')[0])) !== 'application/json'
        || ($_SERVER['HTTP_X_CHAT_REQUEST'] ?? '') !== '1') fail('请求格式不正确', 403);
    if (isset($_SERVER['HTTP_ORIGIN']) && $_SERVER['HTTP_ORIGIN'] !== $origin) fail('请求来源不正确', 403);
    $max = $path === '/api/cat/send' ? 600000 : 16384;
    if (($_SERVER['CONTENT_LENGTH'] ?? 0) > $max) fail('内容太长了', 413);
    $raw = file_get_contents('php://input', false, null, 0, $max+1);
    if (strlen($raw)>$max) fail('内容太长了', 413);
    $data = json_decode($raw);
    if (!is_object($data)) fail('请求格式不正确');
    return (array)$data;
}
function limited(string $bucket, int $max, int $seconds): bool {
    $now = microtime(true);
    $key = hash('sha256', $bucket);
    query('INSERT INTO rate_limits VALUES(?,1,?)
        ON DUPLICATE KEY UPDATE hits=IF(expires<=?,1,hits+1), expires=IF(expires<=?,VALUES(expires),expires)',
        [$key,$now+$seconds,$now,$now]);
    if (random_int(1,64) === 1) query('DELETE FROM rate_limits WHERE expires<? LIMIT 256', [$now]);
    return value('SELECT hits FROM rate_limits WHERE bucket=?', [$key]) > $max;
}
function token(): string {
    return rtrim(strtr(base64_encode(random_bytes(32)), '+/', '-_'), '=');
}
function publicUser(array $u): array {
    return ['id'=>$u['id'], 'username'=>$u['username'], 'nickname'=>$u['nickname']];
}
function clean(mixed $s): string {
    return is_string($s) ? preg_replace('/^\s+|\s+$/u', '', $s) : '';
}
function login(array $b): array {
    $username = strtolower(clean($b['username'] ?? ''));
    $pass = $b['password'] ?? null;
    if (limited('login-ip:'.$_SERVER['REMOTE_ADDR'],45,300) || limited('login-user:'.$username,15,300)) {
        fail('登录尝试太频繁，请 5 分钟后再试',429);
    }
    $u = row('SELECT * FROM users WHERE username=?', [$username]);
    if (!is_string($pass) || mb_strlen($pass,'UTF-8')>128) fail('账号或密码不正确',401);
    // Preserve Werkzeug's PBKDF2 format for existing accounts.
    [$method,$salt,$digest] = explode('$', $u['password'] ?? ('pbkdf2:sha256:600000$dummySalt$'.str_repeat('0',64)));
    $actual = hash_pbkdf2('sha256', $pass, $salt, 600000);
    if (!hash_equals($digest,$actual) || !$u || $method !== 'pbkdf2:sha256:600000') fail('账号或密码不正确',401);
    return $u;
}
