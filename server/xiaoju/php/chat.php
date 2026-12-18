<?php
declare(strict_types=1);

function registerUser(array $b): array {
    global $db, $config;
    if (limited('register:'.$_SERVER['REMOTE_ADDR'],8,3600)) fail('注册尝试太频繁，请一小时后再试',429);
    $invitation = clean($b['invitation'] ?? '');
    if ($invitation === '' || !hash_equals($config['invitation_hash'],hash('sha256',$invitation))) {
        fail('邀请码不正确，请向邀请你的朋友确认');
    }
    $username = strtolower(clean($b['username'] ?? ''));
    $nickname = clean($b['nickname'] ?? '');
    $pass = $b['password'] ?? null;
    if (!preg_match('/^[a-z0-9_]{3,24}$/D',$username)) fail('账号请使用 3–24 位英文字母、数字或下划线');
    if ($nickname === '' || mb_strlen($nickname,'UTF-8')>20) fail('昵称需为 1–20 个字符');
    if (!is_string($pass) || mb_strlen($pass,'UTF-8')<10 || mb_strlen($pass,'UTF-8')>128) fail('密码需为 10–128 个字符');
    $salt = bin2hex(random_bytes(16));
    $hash = 'pbkdf2:sha256:600000$'.$salt.'$'.hash_pbkdf2('sha256',$pass,$salt,600000);
    lockGroup(1);
    if (value('SELECT COUNT(*) FROM users')>=200) fail('当前注册人数已达到上限',403);
    if (value('SELECT 1 FROM users WHERE username=?',[$username])) fail('这个账号已经有人使用了',409);
    query('INSERT INTO users(username,nickname,password,created) VALUES(?,?,?,?)',[$username,$nickname,$hash,microtime(true)]);
    return ['id'=>(int)$db->lastInsertId(),'username'=>$username,'nickname'=>$nickname];
}

function chatUsers(int $uid,float $now): array {
    query('UPDATE users SET seen=? WHERE id=? AND seen<?',[$now,$uid,$now-10]);
    $users = query('SELECT u.id,u.username,u.nickname,u.seen,
      (SELECT COUNT(*) FROM messages m WHERE m.sender=u.id AND m.recipient=? AND m.id>COALESCE(r.last_id,0)) unread,
      (SELECT MAX(created) FROM messages m WHERE (m.sender=? AND m.recipient=u.id)
         OR (m.sender=u.id AND m.recipient=?)) last_message
      FROM users u LEFT JOIN chat_reads r ON r.user_id=? AND r.peer_id=u.id
      WHERE u.id<>? ORDER BY last_message DESC,u.created DESC',[$uid,$uid,$uid,$uid,$uid])->fetchAll();
    foreach ($users as &$u) {
        $u['online'] = $now-$u['seen']<35;
        unset($u['seen']);
    }
    return $users;
}

function chat(string $method, string $path, array $b): never {
    global $secure;
    $cookie = ['path'=>'/', 'secure'=>$secure, 'httponly'=>true, 'samesite'=>'Lax'];
    $session = hash('sha256',$_COOKIE['chat_session'] ?? '');
    $now = microtime(true);
    if ($method === 'POST') {
        if ($path === '/api/register' || $path === '/api/login') {
            $user = $path === '/api/register' ? registerUser($b) : login($b);
            $token = token();
            query('DELETE FROM sessions WHERE expires<?',[$now]);
            query('INSERT INTO sessions VALUES(?,?,?)',[hash('sha256',$token),$user['id'],$now+604800]);
            setcookie('chat_session',$token,$cookie+['expires'=>time()+604800]);
            respond(['user'=>publicUser($user)]);
        }
        if ($path === '/api/logout') {
            query('DELETE FROM sessions WHERE token=?',[$session]);
            setcookie('chat_session','',$cookie+['expires'=>1]);
            respond(['ok'=>true]);
        }
    }
    $user = row('SELECT u.id,u.username,u.nickname FROM sessions s JOIN users u ON u.id=s.user_id
        WHERE s.token=? AND s.expires>?',[$session,$now]);
    if (!$user) fail('请先登录',401);
    $uid = $user['id'];
    if ($method === 'GET' && $path === '/api/me') respond(['user'=>$user]);
    if ($method === 'GET' && $path === '/api/users') {
        respond(['users'=>chatUsers($uid,$now)]);
    }
    if (!preg_match('~^/api/(messages|read)/([0-9]+)$~D',$path,$m)) fail('接口不存在',404);
    $peer = (int)$m[2];
    if ($peer === $uid || !value('SELECT 1 FROM users WHERE id=?',[$peer])) fail('找不到这个朋友',404);
    if ($m[1] === 'read' && $method === 'POST') {
        $last = $b['last_id'] ?? null;
        if (!is_int($last) || $last<0) fail('消息标识不正确');
        $actual = value('SELECT COALESCE(MAX(id),0) FROM messages WHERE sender=? AND recipient=? AND id<=?',[$peer,$uid,$last]);
        if ($actual>0) query('INSERT INTO chat_reads VALUES(?,?,?) ON DUPLICATE KEY UPDATE last_id=GREATEST(last_id,VALUES(last_id))',[$uid,$peer,$actual]);
        respond(['ok'=>true]);
    }
    if ($m[1] === 'messages' && $method === 'GET') {
        $where = '((sender=? AND recipient=?) OR (sender=? AND recipient=?))';
        $args = [$uid,$peer,$peer,$uid];
        $asc = false;
        foreach (['after'=>'>','before'=>'<'] as $key=>$op) {
            $v = $_GET[$key] ?? '0';
            if (!is_string($v) || !preg_match('/^-?[0-9]+$/D',$v)) fail('分页参数不正确');
            if ((int)$v > 0) {
                $where .= " AND id $op ?";
                $args[] = (int)$v;
                if ($key === 'after') $asc = true;
            }
        }
        $order = $asc ? 'ASC' : 'DESC';
        $rows = query("SELECT * FROM messages WHERE $where ORDER BY id $order LIMIT 101",$args)->fetchAll();
        $items = array_slice($rows,0,100);
        $extra = ($_GET['users'] ?? '')==='1' ? ['users'=>chatUsers($uid,$now)] : [];
        respond($extra+['messages'=>$asc ? $items : array_reverse($items),'has_more'=>count($rows)>100]);
    }
    if ($m[1] === 'messages' && $method === 'POST') {
        $text = clean($b['body'] ?? '');
        $cid = $b['client_id'] ?? null;
        if ($text === '' || mb_strlen($b['body'],'UTF-8')>2000) fail('消息需为 1–2000 个字符');
        if (!is_string($cid) || !preg_match('/^[a-zA-Z0-9_-]{8,80}$/D',$cid)) fail('消息标识不正确');
        if (limited('send:'.$uid,60,60)) fail('消息发得太快了，请稍后重试',429);
        $insert = query('INSERT INTO messages(sender,recipient,body,created,client_id)
            VALUES(?,?,?,?,?) ON DUPLICATE KEY UPDATE id=id',[$uid,$peer,$text,$now,$cid]);
        $saved = row('SELECT id,recipient,body FROM messages WHERE sender=? AND client_id=?',[$uid,$cid]);
        if ($saved['recipient']!==$peer || $saved['body']!==$text) fail('消息标识冲突',409);
        respond(['id'=>$saved['id']],$insert->rowCount()===1 ? 201 : 200);
    }
    fail('请求方法不正确',405);
}
