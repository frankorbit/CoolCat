<?php
declare(strict_types=1);

// Breaker V1 uses the arena's account, seats, stake ledger and daily paw reservations.
// Distinct phases keep these tickets out of legacy arena playback and settlement.
function breakerNode(): ?string {
    global $config;
    if (!function_exists('proc_open') || !is_file(__DIR__.'/breaker.mjs')) return null;
    if (array_key_exists('breaker_node',$config)) {
        $path=$config['breaker_node'];
        return is_string($path) && str_starts_with($path,'/') && is_file($path) && is_executable($path) ? $path : null;
    }
    // Shared hosts may only provide Node inside the application's private directory.
    foreach ([__DIR__.'/runtime', ...explode(PATH_SEPARATOR,getenv('PATH')?:'')] as $dir) {
        $path=$dir.'/node';
        if (str_starts_with($dir,'/') && is_file($path) && is_executable($path)) return $path;
    }
    return null;
}

function breakerDrivers(int $a,int $b,string $except,float $now): array {
    if ($a===$b || value('SELECT status FROM cat_friends WHERE low_id=? AND high_id=?',[min($a,$b),max($a,$b)])!=='accepted')
        fail('只能挑战小聚好友',403);
    $names=[];
    foreach ([$a,$b] as $uid) {
        if (battleBusy($uid,$except)) fail('已有待处理战书或比赛',409);
        $d=row('SELECT d.name,p.card FROM battle_accounts p JOIN cat_devices d ON p.token=d.token
            WHERE p.uid=? AND p.ready=1 AND d.seen>? AND d.expires>?',[$uid,$now-35,$now]);
        if (!$d || empty(battleRead($d['card'])['breaker'])) fail('双方需要在线、开启串门并使用新版战车工坊',409);
        $names[]=$d['name']?:'小猫';
    }
    $last=value("SELECT MAX(accepted) FROM battle_matches WHERE pair_key=? AND phase='carDone'",[min($a,$b).'-'.max($a,$b)]);
    if ($last && $last+600>$now) fail('同一好友的破坏赛需间隔 10 分钟',409);
    return $names;
}

// Never hold the global relay lock during physics. The caller must recheck
// the device, consent, ticket and deadline under a fresh lock afterwards.
function breakerSimulate(array $cars): array {
    global $db;
    $db->commit();
    $node=breakerNode();
    if (!$node) fail('战车裁判暂不可用',503);
    $proc=proc_open([$node,'--max-old-space-size=96',__DIR__.'/breaker.mjs'],
        [['pipe','r'],['pipe','w'],['file','/dev/null','a']],$pipes);
    if (!$proc) fail('战车裁判暂不可用',503);
    fwrite($pipes[0],battleJson($cars));
    fclose($pipes[0]);
    stream_set_timeout($pipes[1],4);
    $raw=stream_get_contents($pipes[1],16384);
    if (stream_get_meta_data($pipes[1])['timed_out']) proc_terminate($proc,9);
    fclose($pipes[1]);
    $out=json_decode($raw?:'{}',true);
    if (proc_close($proc)!==0 || !$out) fail('战车裁判暂不可用',503);
    if (!empty($out['invalid'])) fail('请检查车轮、孔位、武器与竞技功率');
    if (count($out['cars']??[])!==count($cars) || (count($cars)===2 && !isset($out['result']['win'])))
        fail('战车裁判数据错误',503);
    return $out;
}

function breakerCommand(array $d,array $b,float $now): never {
    if (breakerNode()===null) fail('服务器尚未开启破坏赛',503);
    if (empty(battleRead(value('SELECT card FROM battle_accounts WHERE uid=?',[$d['id']])?:'{}')['breaker']))
        fail('请先连接新版战车工坊',409);
    $uid=$d['id'];
    $action=$b['action']??'';
    $id=$b['id']??'';
    if ($action!=='invite' && (!is_string($id)||!preg_match('/^[0-9a-f]{32}$/D',$id))) fail('场次无效');
    if ($action==='invite'||$action==='accept') {
        $cars=[];
        if ($action==='invite') {
            $a=$uid; $peer=$b['peer']??0;
            if (!is_int($peer)||$peer<=0) fail('请选择好友');
            $id='';
        } else {
            $m=row("SELECT * FROM battle_matches WHERE id=? AND phase='carInvite' AND b=?",[$id,$uid]);
            if (!$m) fail('战书已失效',409);
            $a=$m['a']; $peer=$uid;
            $cars[]=battleRead($m['header'])['cars'][0];
        }
        breakerDrivers($a,$peer,$id,$now);
        $car=$b['car']??null;
        if (!is_object($car)||strlen(json_encode($car))>4096) fail('蓝图无效');
        $cars[]=$car;
        $out=breakerSimulate($cars);
        $now=relayLock();
        if (!value('SELECT 1 FROM cat_devices WHERE user_id=? AND token=? AND expires>?',[$uid,$d['token'],$now]))
            fail('请重新登录',401);
        $names=breakerDrivers($a,$peer,$id,$now);
        $header=battleJson(['cars'=>$out['cars'],'names'=>$names]);
        if ($action==='invite') {
            $id=bin2hex(random_bytes(16));
            query("INSERT INTO battle_matches(id,a,b,pair_key,phase,deadline,header) VALUES(?,?,?,?,'carInvite',?,?)",
                [$id,$a,$peer,min($a,$peer).'-'.max($a,$peer),$now+60,$header]);
            query('INSERT INTO battle_seats(bout,uid) VALUES(?,?),(?,?)',[$id,$a,$id,$peer]);
        } else {
            if (!query("UPDATE battle_matches SET phase='carOpen',header=?,report=?,accepted=?,day=?,deadline=?
                WHERE id=? AND phase='carInvite' AND deadline>?",
                [$header,battleJson($out['result']),$now,battleDay($now),$now+45,$id,$now])->rowCount()) fail('战书已失效',409);
        }
    } elseif ($action==='decline') {
        if (!query("UPDATE battle_matches SET phase='carDecline' WHERE id=? AND (a=? OR b=?) AND phase='carInvite'",
            [$id,$uid,$uid])->rowCount()) fail('战书已失效',409);
    } elseif ($action==='bet') {
        $m=row("SELECT * FROM battle_matches WHERE id=? AND phase='carOpen' AND deadline>?",[$id,$now]);
        if (!$m) fail('已封盘',409);
        if ($uid===$m['a']||$uid===$m['b']) fail('参赛者不能押注',403);
        $side=$b['side']??null; $stake=$b['stake']??null;
        if (!in_array($side,[0,1],true)||!is_int($stake)||$stake<1||$stake>5) fail('只能单边押 1～5 条');
        $old=row('SELECT stake,side FROM battle_seats WHERE bout=? AND uid=?',[$id,$uid]);
        if ($old) {
            if ($old['stake']!==$stake||$old['side']!==$side) fail('本场已押注',409);
        } else {
            if (!query('UPDATE battle_accounts SET fish=fish-? WHERE uid=? AND fish>=?',[$stake,$uid,$stake])->rowCount())
                fail('鱼干不足',409);
            query('INSERT INTO battle_seats(bout,uid,side,stake) VALUES(?,?,?,?)',[$id,$uid,$side,$stake]);
            battleBook($uid,'stake',$id,$now,0,-$stake);
            $w=pawLoad($uid,$now);
            if (pawCanBet(pawPairs($w),$m['pair_key']))
                query('INSERT INTO paw_bets(bout,uid,day,pair_key,bonus) VALUES(?,?,?,?,2)',[$id,$uid,$w['day'],$m['pair_key']]);
        }
    } elseif ($action==='replay') {
        $m=row("SELECT header,report FROM battle_matches WHERE id=? AND phase IN ('carLive','carDone')",[$id]);
        if (!$m||!$m['report']) fail('回放尚未开放',409);
        respond(['cars'=>battleRead($m['header'])['cars'],'result'=>battleRead($m['report'])]);
    } else fail('未知战车操作');
    respond(['ok'=>true,'id'=>$id]);
}

// Proportional pool. Remainder order is deterministic, no fish are minted or lost.
function breakerPool(array $bets,int $win): ?array {
    $total=$winning=0;
    $shares=[];
    foreach ($bets as $b) {
        $total+=$b['stake'];
        if ($win===1-2*$b['side']) {
            $winning+=$b['stake'];
            $shares[$b['uid']]=$b['stake'];
        }
    }
    if (!$winning||$winning===$total) return null;
    $left=$total;
    $remainders=[];
    foreach ($shares as $uid=>$stake) {
        $shares[$uid]=intdiv($total*$stake,$winning);
        $left-=$shares[$uid];
        $remainders[$uid]=($total*$stake)%$winning;
    }
    arsort($remainders,SORT_NUMERIC);
    foreach (array_keys($remainders) as $uid) {
        if ($left===0) break;
        --$left;
        ++$shares[$uid];
    }
    return $shares;
}

function breakerTick(float $now): void {
    $rows=query("SELECT * FROM battle_matches WHERE phase IN ('carInvite','carOpen','carLive') AND deadline<=?
        ORDER BY deadline,id FOR UPDATE",[$now])->fetchAll();
    foreach ($rows as $m) {
        $id=$m['id'];
        if ($m['phase']==='carInvite') {
            query("UPDATE battle_matches SET phase='carExpired' WHERE id=?",[$id]);
            continue;
        }
        $result=json_decode($m['report']??'',true);
        $valid=in_array($result['win']??null,[-1,0,1],true) && isset($result['seconds'],$result['grid'],$result['reason']);
        if ($valid && $m['phase']==='carOpen') {
            $m['deadline']+=$result['seconds'];
            query("UPDATE battle_matches SET phase='carLive',deadline=? WHERE id=?",[$m['deadline'],$id]);
            if ($now<$m['deadline']) continue;
        }
        $bets=query('SELECT uid,stake,side FROM battle_seats WHERE bout=? AND stake>0 ORDER BY uid',[$id])->fetchAll();
        $shares=breakerPool($bets,$valid?$result['win']:0);
        foreach ($bets as $b) {
            $uid=$b['uid'];
            $amount=$shares===null?$b['stake']:($shares[$uid]??0);
            query('UPDATE battle_seats SET payout=? WHERE bout=? AND uid=?',[$amount,$id,$uid]);
            query('UPDATE battle_accounts SET fish=fish+? WHERE uid=?',[$amount,$uid]);
            battleBook($uid,$shares===null?'refund':'payout',$id,$now,0,$amount);
        }
        if ($shares===null) query('DELETE FROM paw_bets WHERE bout=?',[$id]);
        else battlePublishBets($id,$now,'raceBet');
        if ($valid) {
            foreach ([$m['a'],$m['b']] as $i=>$uid) {
                $w=pawLoad($uid,$now);
                if (!$w['opened']) continue;
                $before=$w['earned'];
                $reward=pawActivity($w,'raced');
                if ($result['win']===1-2*$i) $reward+=pawActivity($w,'raceWin');
                if ($reward) pawPost($w,'race:'.$id,'race',$id,$reward,$now);
                pawFinishActivity($w,$before,$now);
            }
        }
        query("UPDATE battle_matches SET phase='carDone',settlement=? WHERE id=?",
            [battleJson(['win'=>$valid?$result['win']:null,'refund'=>$shares===null]),$id]);
    }
}

function breakerPoll(int $uid,array $w,array $pairs,int $fish,float $now): array {
    $rows=query("SELECT m.id,m.a,m.b,m.phase,m.deadline,m.header,m.settlement,s.side,s.stake,s.payout,p.award
        FROM battle_matches m LEFT JOIN battle_seats s ON m.id=s.bout AND s.uid=?
        LEFT JOIN paw_bets p ON p.bout=m.id AND p.uid=s.uid
        WHERE (m.phase='carInvite' AND s.uid IS NOT NULL) OR m.phase IN ('carOpen','carLive')
        OR (m.phase='carDone' AND (s.uid IS NOT NULL OR m.deadline>?))
        ORDER BY (m.phase='carDone'),(s.uid IS NOT NULL) DESC,m.deadline DESC LIMIT 12",[$uid,$now-15])->fetchAll();
    $totals=battleSupport(array_column($rows,'id'));
    $access=battleAudience($uid,array_merge(array_column($rows,'a'),array_column($rows,'b')));
    $matches=[];
    foreach ($rows as $m) {
        $id=$m['id'];
        $h=battleRead($m['header']);
        $mine=$uid===$m['a']?0:($uid===$m['b']?1:-1);
        foreach ([$m['a'],$m['b']] as $i=>$owner) {
            if ($owner!==$uid && !in_array($access[$owner]??'',['public','friend'],true)) $h['names'][$i]='隐身猫';
        }
        $v=['id'=>$id,'phase'=>$m['phase'],'deadline'=>$m['deadline'],'mine'=>$mine,'names'=>$h['names'],
            'hulls'=>array_column($h['cars'],'hull'),'stake'=>$m['stake']??0,'side'=>$m['side'],'pool'=>$totals[$id]??[],
            'eligible'=>pawCanBet($pairs,min($m['a'],$m['b']).'-'.max($m['a'],$m['b']))];
        if ($m['phase']==='carDone') $v+=battleRead($m['settlement'])+['paid'=>$m['payout']??0,'award'=>$m['award']??0];
        $matches[]=$v;
    }
    return ['matches'=>$matches,'now'=>$now,'fish'=>$fish,'coins'=>$w['balance'],'opened'=>(bool)$w['opened'],'earned'=>$w['earned'],
        'price'=>PAW_FISH_PRICE,'left'=>PAW_FISH_LIMIT-$w['bought'],'friends'=>[],'ready'=>false];
}
