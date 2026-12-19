<?php
declare(strict_types=1);

// Always enter through relayLock or the cron worker's lockGroup(2).
function lotteryHits(string $number, string $draw): int {
    $hits = 0;
    for ($i=0; $i<3; ++$i) if ($number[$i] === $draw[$i]) ++$hits;
    return $hits;
}

function lotteryDraw(int $day, float $now): string {
    $number = value('SELECT number FROM lottery_draws WHERE day=?',[$day]);
    if ($number === false) {
        $number = sprintf('%03d',random_int(0,999));
        query('INSERT INTO lottery_draws VALUES(?,?,?)',[$day,$number,$now]);
    }
    return $number;
}

// A settled ticket doubles as a durable mailbox entry. Never credit on read.
function lotteryTick(float $now, ?int $viewer=null): int {
    $today = battleDay($now);
    $draws = [$today-1 => lotteryDraw($today-1,$now)];
    $tickets = query('SELECT uid,day,number FROM lottery_tickets WHERE settled IS NULL AND day<?
        ORDER BY day LIMIT 50 FOR UPDATE',[$today])->fetchAll();
    if ($viewer && count($tickets) === 50) {
        $mine = row('SELECT uid,day,number FROM lottery_tickets WHERE uid=? AND day=? AND settled IS NULL FOR UPDATE',
            [$viewer,$today-1]);
        if ($mine && !in_array($mine,$tickets,true)) $tickets[]=$mine;
    }
    foreach ($tickets as $ticket) {
        ['day'=>$day,'uid'=>$uid,'number'=>$number] = $ticket;
        $draws[$day] ??= lotteryDraw($day,$now);
        $hits = lotteryHits($number,$draws[$day]);
        $prize = [0,2,5,20][$hits];
        battleAccount($uid,$now);
        if ($prize) {
            battleBook($uid,'lotteryWin',(string)$day,$now,0,$prize);
            query('UPDATE battle_accounts SET fish=fish+? WHERE uid=?',[$prize,$uid]);
        }
        query('UPDATE lottery_tickets SET hits=?,prize=?,settled=? WHERE uid=? AND day=?',
            [$hits,$prize,$now,$uid,$day]);
    }
    return count($tickets);
}

function lotteryLetters(int $uid, int $before): array {
    $rows = query('SELECT t.day,t.number,d.number AS draw,t.hits,t.prize,t.seen
        FROM lottery_tickets t JOIN lottery_draws d ON d.day=t.day
        WHERE t.uid=? AND t.day<? AND t.settled IS NOT NULL ORDER BY t.day DESC LIMIT 11',[$uid,$before])->fetchAll();
    return ['letters'=>array_slice($rows,0,10),'more'=>count($rows)>10];
}

function lotteryView(int $uid, int $today): array {
    global $config;
    return lotteryLetters($uid,$today) + [
        'day'=>$today,'sales'=>($config['lottery_sales'] ?? true) === true,
        'ticket'=>value('SELECT number FROM lottery_tickets WHERE uid=? AND day=?',[$uid,$today]) ?: null,
        'previous'=>value('SELECT number FROM lottery_draws WHERE day=?',[$today-1]) ?: null,
        'unread'=>(int)value('SELECT COUNT(*) FROM lottery_tickets WHERE uid=? AND seen=0 AND settled IS NOT NULL',[$uid])
    ];
}

function lotteryCommand(int $uid, array $b, float $now): never {
    global $config;
    $today = battleDay($now);
    $action = $b['action'] ?? null;
    $day = $b['day'] ?? null;
    if ($action === 'history' && is_int($b['before'] ?? null)) {
        respond(lotteryLetters($uid,min($today,$b['before'])));
    }
    if (!is_int($day) || $day<1 || $day>$today) fail('请刷新彩票期号',409);
    if ($action === 'read') {
        query('UPDATE lottery_tickets SET seen=1 WHERE uid=? AND day=? AND settled IS NOT NULL',[$uid,$day]);
    } elseif ($action === 'buy') {
        $number = $b['number'] ?? null;
        $id = $b['event'] ?? null;
        if (!is_string($number) || !preg_match('/^[0-9]{3}$/D',$number)) fail('请输入三位半角数字');
        if (!is_string($id) || !preg_match('/^[0-9a-f]{32}$/D',$id)) fail('订单编号不正确');
        $old = row('SELECT day,number FROM lottery_tickets WHERE uid=? AND request_id=?',[$uid,$id]);
        if ($old) {
            if ($old['day']!==$day || $old['number']!==$number) fail('订单编号已使用',409);
        } else {
            if ($day!==$today) fail('本期已截止，请重新选号',409);
            if (($config['lottery_sales'] ?? true)!==true) fail('暂停售票',409);
            if (value('SELECT 1 FROM lottery_tickets WHERE uid=? AND day=?',[$uid,$day])) fail('今天已购票',409);
            $p = battleAccount($uid,$now);
            if ($p['fish']<1) fail('小鱼干不足',409);
            query('INSERT INTO lottery_tickets(uid,day,number,request_id,bought) VALUES(?,?,?,?,?)',[$uid,$day,$number,$id,$now]);
            battleBook($uid,'lotteryBuy',(string)$day,$now,0,-1);
            query('UPDATE battle_accounts SET fish=fish-1 WHERE uid=?',[$uid]);
        }
    } else fail('不支持的彩票操作');
    respond(['lottery'=>lotteryView($uid,$today),'now'=>$now,
        'fish'=>value('SELECT fish FROM battle_accounts WHERE uid=?',[$uid])]);
}
