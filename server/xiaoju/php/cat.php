<?php
declare(strict_types=1);

require_once __DIR__.'/battle.php';

function relayLock(): float {
    $cleaned = lockGroup(2);
    $now = microtime(true);
    if ($cleaned < $now-5) {
        query('DELETE FROM cat_events WHERE created<?',[$now-120]);
        query('DELETE FROM cat_links WHERE created<?',[$now-3600]);
        query('DELETE FROM cat_devices WHERE expires<=?',[$now]);
        query('UPDATE xj_locks SET cleaned=? WHERE id=2',[$now]);
    }
    return $now;
}

function sever(string $key, ?int $peer=null): void {
    $args = [$key,$key];
    $where = '(a=? OR b=?)';
    if ($peer !== null) {
        $where .= ' AND (a=? OR b=?)';
        $other = value('SELECT token FROM cat_devices WHERE user_id=?',[$peer]);
        if (!$other) return;
        array_push($args,$other,$other);
    }
    query("DELETE FROM cat_events WHERE link_id IN (SELECT id FROM cat_links WHERE $where)",$args);
    query("UPDATE cat_links SET closed=1 WHERE $where",$args);
}

function relay(string $action, array $b): never {
    if ($action === 'login') {
        $u = login($b);
        $token = token();
        $now = relayLock();
        // Cascade invalidates the previous device's channels and queued messages.
        query('DELETE FROM cat_devices WHERE user_id=?',[$u['id']]);
        query('INSERT INTO cat_devices(token,user_id,expires) VALUES(?,?,?)',
              [hash('sha256',$token),$u['id'],$now+30*86400]);
        respond(['token'=>$token,'user'=>publicUser($u)]);
    }
    $auth = $_SERVER['HTTP_AUTHORIZATION'] ?? $_SERVER['REDIRECT_HTTP_AUTHORIZATION'] ?? '';
    if (!str_starts_with($auth,'Bearer ') || strlen($auth)>160) fail('请登录小聚账号',401);
    $key = hash('sha256',substr($auth,7));
    if ($action === 'send' || $action === 'friends/request' || $action === 'battle') {
        $uid = value('SELECT user_id FROM cat_devices WHERE token=? AND expires>?',[$key,microtime(true)]);
        if (!$uid) fail('请重新登录小聚账号',401);
        if ($action === 'battle' && (($b['op'] ?? '')==='challenge' || (($b['op']??'')==='breaker' && in_array($b['action']??null,['invite','accept'],true))) && limited('battle-invite:'.$uid,20,60))
            fail('下战书过于频繁',429);
        if ($action === 'send' && limited('cat-send:'.$uid,240,60)) fail('互动过于频繁',429);
        if ($action === 'friends/request' && limited('cat-friend:'.$uid,20,3600)) fail('申请过于频繁，请稍后重试',429);
    }
    $now = relayLock();
    $d = row('SELECT d.*,u.id,u.username,u.nickname FROM cat_devices d JOIN users u ON u.id=d.user_id
        WHERE d.token=? AND d.expires>?',[$key,$now]);
    if (!$d) fail('登录已过期，或账号已在另一台 CoolCat 登录',401);
    $uid = $d['id'];
    switch ($action) {
        case 'battle': battleCommand($d,$b,$now);
        case 'logout':
            query('DELETE FROM cat_devices WHERE token=?',[$key]);
            respond(['ok'=>true]);
        case 'visibility':
            $v = $b['visibility'] ?? '';
            if (!in_array($v,['private','public'],true)) fail('请选择私密或公开');
            query('INSERT INTO cat_profiles VALUES(?,?) ON DUPLICATE KEY UPDATE visibility=VALUES(visibility)',[$uid,$v]);
            respond(['visibility'=>$v]);
        case 'friends/request':
            $name = strtolower(clean($b['username'] ?? ''));
            if (!preg_match('/^[a-z0-9_]{3,24}$/D',$name)) fail('请输入完整的小聚账号');
            $peer = value('SELECT id FROM users WHERE username=?',[$name]);
            if (!$peer) fail('没有找到这个账号',404);
            if ($peer === $uid) fail('不能添加自己');
            $pair = [min($uid,$peer),max($uid,$peer)];
            if (value('SELECT 1 FROM cat_friends WHERE low_id=? AND high_id=?',$pair)) fail('已是好友或已有待处理的申请',409);
            query("INSERT INTO cat_friends VALUES(?,?,?,'pending',?)",[...$pair,$uid,$now]);
            respond(['ok'=>true],201);
        case 'poll': poll($d,$b,$now);
        case 'send': sendEvent($d,$b,$now);
    }
    if (!preg_match('~^friends/([0-9]+)$~D',$action,$m)) fail('接口不存在',404);
    $peer = (int)$m[1];
    $pair = [min($uid,$peer),max($uid,$peer)];
    $op = $b['action'] ?? '';
    if (!in_array($op,['remove','accept'],true)) fail('操作不正确');
    $f = row('SELECT * FROM cat_friends WHERE low_id=? AND high_id=?',$pair);
    if (!$f) fail('申请或好友已不存在',404);
    if ($op === 'accept') {
        if ($f['status']!=='pending' || $f['requester']===$uid) fail('只能同意对方发来的申请',403);
        query("UPDATE cat_friends SET status='accepted' WHERE low_id=? AND high_id=?",$pair);
    } else {
        sever($key,$peer);
        query('DELETE FROM cat_friends WHERE low_id=? AND high_id=?',$pair);
    }
    respond(['ok'=>true]);
}

function poll(array $d, array $b, float $now): never {
    $uid = $d['id'];
    $key = $d['token'];
    $b += ['peer_id'=>'','name'=>'','door'=>'closed','version'=>7,'after'=>0,'enabled'=>false,
           'arena'=>false,'power'=>null,'claw'=>false];
    $peerID = $b['peer_id'];
    // Only pre-V2 clients can supply legacy device power. battleSave publishes the account value.
    $power = ($b['battleVersion'] ?? 0)===2 ? null : $b['power'];
    $after = $b['after'];
    if (!is_string($peerID) || !preg_match('/^[a-zA-Z0-9_-]{8,64}$/D',$peerID)) fail('设备标识不正确');
    if (!is_string($b['name']) || mb_strlen($b['name'],'UTF-8')>40
        || !in_array($b['door'],['open','closed','antisocial'],true)
        || !is_int($b['version']) || $b['version']<1 || $b['version']>100
        || !is_bool($b['arena']) || !is_bool($b['claw'])
        || ($power!==null && (!is_int($power) || $power<1 || $power>100))) fail('猫咪信息不正确');
    if (!is_int($after) || $after<0 || !is_bool($b['enabled'])) fail('同步参数不正确');
    if ($d['peer_id']!=='' && ($d['peer_id']!==$peerID || ($d['enabled'] && !$b['enabled']))) sever($key);
    if (($b['battleVersion'] ?? 0)===2) $power = $d['power'];
    query('UPDATE cat_devices SET seen=?,enabled=?,peer_id=?,name=?,door=?,version=?,arena=?,power=?,claw=? WHERE token=?',
        [$now,(int)$b['enabled'],$peerID,$b['name'],$b['door'],$b['version'],(int)$b['arena'],$b['arena']?$power:null,(int)$b['claw'],$key]);
    $battle = battlePoll($d,$b,$now);
    if ($battle !== null && $b['arena'] && $power !== $battle['power'])
        query('UPDATE cat_devices SET power=? WHERE token=?',[$battle['power'],$key]);
    if ($after) query('DELETE FROM cat_events WHERE recipient=? AND id<=?',[$key,$after]);
    $contacts = $allowed = [];
    $friends = query('SELECT f.status,f.requester,u.id,u.username,u.nickname,d.peer_id,d.name,d.door,
        d.version,d.arena,d.power,d.claw,v.card,
        IF(v.token=d.token AND v.ready=1,FLOOR(v.stamina),NULL) AS stamina,(v.token=d.token AND v.ready=1) AS ranked,d.seen,d.enabled,d.expires
        FROM cat_friends f JOIN users u ON u.id=IF(f.low_id=?,f.high_id,f.low_id)
        LEFT JOIN cat_devices d ON d.user_id=u.id LEFT JOIN battle_accounts v ON v.uid=u.id WHERE f.low_id=? OR f.high_id=? ORDER BY u.username',[$uid,$uid,$uid]);
    if (isset($battle['breaker'])) $battle['breaker']['ready']=$b['enabled'] && $b['door']!=='antisocial';
    foreach ($friends as $r) {
        $accepted = $r['status']==='accepted';
        $online = $accepted && $r['enabled'] && $r['seen']>$now-35 && $r['expires']>$now;
        if (isset($battle['breaker']) && $online && $r['ranked'] && !empty(battleRead($r['card'])['breaker']))
            $battle['breaker']['friends'][]=['id'=>$r['id'],'name'=>$r['name']?:$r['nickname']];
        if ($online) $allowed[$r['id']] = true;
        // Pending requests carry account information only.
        $device = $accepted ? $r : [];
        $contacts[] = publicUser($r) + [
            'status'=>$r['status'],'incoming'=>$r['requester']!==$uid,'online'=>$online,
            'peer_id'=>$device['peer_id'] ?? '','name'=>($device['name'] ?? '') ?: $r['nickname'],
            'door'=>$device['door'] ?? 'closed','version'=>$device['version'] ?? 7,
            'stamina'=>$online && isset($device['stamina']) ? (int)$device['stamina'] : null,
            'ranked'=>$online && !empty($device['ranked']), 'arena'=>!empty($device['arena']),'power'=>$device['power'] ?? null,'claw'=>!empty($device['claw'])
        ];
    }
    $visibility = value('SELECT visibility FROM cat_profiles WHERE user_id=?',[$uid]) ?: 'private';
    $directory = [];
    if ($visibility === 'public') {
        $rows = query("SELECT u.id,u.username,u.nickname,d.seen,d.expires FROM users u
            JOIN cat_profiles p ON p.user_id=u.id LEFT JOIN cat_devices d ON d.user_id=u.id
            WHERE p.visibility='public' AND u.id<>? ORDER BY u.username",[$uid]);
        foreach ($rows as $r) $directory[] = publicUser($r)+['online'=>$r['seen']>$now-35 && $r['expires']>$now];
    }
    $active = query('SELECT l.id FROM cat_links l JOIN cat_devices d ON d.token=IF(l.a=?,l.b,l.a)
        WHERE (l.a=? OR l.b=?) AND l.closed=0 AND d.seen>? AND d.enabled=1 AND d.expires>? AND l.created>?',
        [$key,$key,$key,$now-35,$now,$now-3600])->fetchAll(PDO::FETCH_COLUMN);
    $events = [];
    $size = 0;
    $rows = query('SELECT e.*,d.user_id,d.peer_id,d.name FROM cat_events e JOIN cat_devices d ON d.token=e.sender
        WHERE e.recipient=? AND e.id>? AND e.created>=? ORDER BY e.id LIMIT 64',[$key,$after,$now-120]);
    foreach ($rows as $r) {
        if (!isset($allowed[$r['user_id']])) continue;
        $active[] = $r['link_id'];
        $size += strlen($r['message'] ?? '');
        if ($size>600000) continue;
        $events[] = ['id'=>$r['id'],'sender'=>$r['user_id'],'peer_id'=>$r['peer_id'],'name'=>$r['name'],
            'channel'=>$r['link_id'],'message'=>$r['message'],'closing'=>(bool)$r['closing']];
    }
    // Recheck membership and visibility before deciding whether the client
    // may reuse its list. Online state and stamina are part of the fingerprint.
    $people = ['friends'=>$contacts,'directory'=>$directory];
    if (is_string($b['peopleStamp'] ?? null)) {
        $stamp = hash('sha256', battleJson([$uid,$visibility,$contacts,$directory]));
        if ($b['peopleStamp']===$stamp) $people = ['reusePeople'=>true];
        $people['peopleStamp'] = $stamp;
    }
    respond($people + ['battle'=>$battle,'user'=>publicUser($d),'events'=>$events,
             'active_channels'=>array_values(array_unique($active)),'visibility'=>$visibility]);
}

// Only the authenticated host can act on a guest. The guest confirms arrival
// with enter (normal visit) or grabbed (the host initiated a claw visit).
function visitConductEvent(string $channel, int $uid, string $kind, object $body, float $now): void {
    if ($kind==='knock' || $kind==='bye') {
        $text = $kind==='knock' ? ($body->letter ?? null) : ($body->reply ?? null);
        if (visitAbusive($text) && !value("SELECT 1 FROM battle_ledger WHERE uid=? AND kind='abuse' AND ref=?",[$uid,$channel]))
            battleBook($uid,'abuse',$channel,$now);
    }
    if ($kind==='enter' || $kind==='grabbed') {
        query("UPDATE cat_visit_state SET phase='visit' WHERE link_id=? AND host<>? AND phase=?",
            [$channel,$uid,$kind]);
        return;
    }
    if ($kind==='bye') {
        query("UPDATE cat_visit_state SET phase='ended' WHERE link_id=? AND host=?",[$channel,$uid]);
        return;
    }
    $event = $body->event ?? null;
    if ($kind!=='happened' || !in_array($event,['leash','unleash','hit'],true)) return;
    $v = row('SELECT * FROM cat_visit_state WHERE link_id=? AND host=? FOR UPDATE',[$channel,$uid]);
    if (!$v) return;
    if ($event==='leash' && $v['phase']==='visit') {
        $span = $body->seconds ?? 600;
        if (!is_float($span) && !is_int($span)) return;
        query("UPDATE cat_visit_state SET phase='tied',until_ts=? WHERE link_id=?",
            [$now+max(0,min(600,$span)),$channel]);
        return;
    }
    if (!in_array($v['phase'],['visit','tied'],true)) return;
    if ($event==='unleash' && $v['phase']==='tied') {
        query("UPDATE cat_visit_state SET phase='ended' WHERE link_id=?",[$channel]);
        return;
    }
    // A punch normally lasts 1.8 s. Ignore immediate redeliveries,
    // repeated leash messages and hits after expiry.
    if ($event!=='hit' || ($v['phase']==='tied' && $now>=$v['until_ts']) || $now-$v['last_hit']<0.5) return;
    query('UPDATE cat_visit_state SET last_hit=? WHERE link_id=?',[$now,$channel]);
    battleBook($uid,'punch',bin2hex(random_bytes(16)),$now);
}

function sendEvent(array $d, array $b, float $now): never {
    $uid = $d['id'];
    $key = $d['token'];
    $peer = $b['peer'] ?? null;
    $channel = $b['channel'] ?? '';
    $message = $b['message'] ?? null;
    $b += ['closing'=>false];
    $closing = $b['closing'];
    if (!is_int($peer) || !is_string($channel) || !preg_match('/^[a-zA-Z0-9-]{32,64}$/D',$channel) || !is_bool($closing)) {
        fail('转发参数不正确');
    }
    $kind = null;
    if ($message!==null) {
        if (!is_string($message) || strlen($message)>524288) fail('互动内容过大',413);
        $parsed = json_decode($message);
        if (json_last_error()!==JSON_ERROR_NONE) fail('互动内容格式不正确');
        $types = ['knock','welcome','answering','busy','enter','recall','read','happened','fought','bye','challenge','duel','grab','grabbed'];
        if (!is_object($parsed) || count((array)$parsed)!==1) fail('互动类型不支持');
        $kind = array_key_first((array)$parsed);
        if (!in_array($kind,$types,true) || !is_object($parsed->$kind)) fail('互动类型不支持');
    } elseif (!$closing) fail('缺少互动内容');
    if (value('SELECT status FROM cat_friends WHERE low_id=? AND high_id=?',[min($uid,$peer),max($uid,$peer)])!=='accepted') {
        fail('只有双方同意的好友可以互动',403);
    }
    $target = row('SELECT * FROM cat_devices WHERE user_id=? AND expires>? AND seen>? AND enabled=1',[$peer,$now,$now-35]);
    if (!$target || !$d['enabled'] || $d['seen']<$now-35) fail('好友离线或未开启串门',409);
    $other = $target['token'];
    $link = row('SELECT * FROM cat_links WHERE id=?',[$channel]);
    if ($link) {
        if (!(($link['a']===$key && $link['b']===$other) || ($link['a']===$other && $link['b']===$key))) fail('不属于这次互动',403);
        if ($link['closed'] || $link['created']<$now-3600) fail('这次互动已结束',409);
    } else {
        if (!in_array($kind,['knock','challenge','grab'],true)) fail('请先发起串门',409);
        if ($kind==='challenge' && (!$target['arena'] || !$d['arena'])) fail('对方版本太旧，接不了战书',409);
        if ($kind==='grab' && (!$target['claw'] || !$d['claw'])) fail('对方版本太旧，飞爪抓不走',409);
        if ($target['door']==='antisocial' || $d['door']==='antisocial') fail('当前不接待串门',409);
        if (value('SELECT COUNT(*) FROM cat_links WHERE (a=? OR b=?) AND closed=0',[$key,$key])>=8) fail('同时进行的互动太多',429);
        query('INSERT INTO cat_links VALUES(?,?,?,?,0)',[$channel,$key,$other,$now]);
        if ($kind==='knock' || $kind==='grab') {
            query('INSERT INTO cat_visit_state(link_id,host,phase) VALUES(?,?,?)',
                [$channel,$kind==='knock' ? $peer : $uid,$kind==='knock' ? 'enter' : 'grabbed']);
        }
    }
    $q = row('SELECT COUNT(*) n,COALESCE(SUM(OCTET_LENGTH(message)),0) bytes_total FROM cat_events WHERE recipient=?',[$other]);
    if ($q['n']>=64 || $q['bytes_total']+strlen($message ?? '')>2097152) fail('好友暂时无法接收更多互动',429);
    query('INSERT INTO cat_events(recipient,sender,link_id,message,closing,created) VALUES(?,?,?,?,?,?)',
        [$other,$key,$channel,$message,(int)$closing,$now]);
    if ($kind!==null) visitConductEvent($channel,$uid,$kind,$parsed->$kind,$now);
    if ($closing) query('UPDATE cat_links SET closed=1 WHERE id=?',[$channel]);
    respond(['ok'=>true]);
}
