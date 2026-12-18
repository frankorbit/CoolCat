<?php
declare(strict_types=1);

// All callers hold relayLock. Never accept a balance, price, odds or a reward from the client.
const PAW_FISH_PRICE = 8;
const PAW_FISH_LIMIT = 3;
const PAW_PRICES = ['yarn'=>24,'garden'=>48,'scratch'=>72,'fountain'=>96,'litter'=>120,
    'wand'=>144,'tunnel'=>168,'tree'=>216,'cushion'=>24,'boxTunnel'=>60,'shelf'=>60];
const PAW_UPGRADES = ['tank'=>120,'box'=>60,'bed'=>60,'dish'=>60,'yarn'=>60,'garden'=>90,
    'scratch'=>60,'fountain'=>90,'litter'=>60,'wand'=>90,'tunnel'=>90,'tree'=>120];
const PAW_EFFECTS = ['paper'=>3,'bubbles'=>4,'bouquet'=>6];
const PAW_THEMES = ['theme.cream'=>360,'theme.forest'=>480,'theme.night'=>600];
const PAW_ACTIVITIES = ['care'=>[6],'catch'=>[6,2],'mouse'=>[4],'caught'=>[2],
    'play'=>[4],'tend'=>[4],'trip'=>[4]];

function pawLoad(int $uid,float $now): array {
    $day=battleDay($now);
    $w=row('SELECT * FROM paw_wallets WHERE uid=? FOR UPDATE',[$uid]);
    if (!$w) {
        query("INSERT INTO paw_wallets(uid,day,actions,items) VALUES(?,?,'[]','[]')",[$uid,$day]);
        $w=row('SELECT * FROM paw_wallets WHERE uid=?',[$uid]);
    }
    $w['items']=battleRead($w['items']);
    $w['actions']=battleRead($w['actions']);
    if ($w['day']<$day) {
        $w['day']=$day;
        $w['bought']=$w['earned']=0;
        $w['actions']=[];
    }
    return $w;
}
function pawSave(array $w): void {
    query('UPDATE paw_wallets SET balance=?,stamps=?,opened=?,day=?,earned=?,bought=?,actions=?,items=? WHERE uid=?',
        [$w['balance'],$w['stamps'],$w['opened'],$w['day'],$w['earned'],$w['bought'],
         battleJson($w['actions']),battleJson($w['items']),$w['uid']]);
}
function pawPost(array &$w,string $ref,string $kind,string $item,int $delta,float $now): void {
    if ($w['balance']+$delta<0) fail('爪币不足',409);
    $w['balance']+=$delta;
    query('INSERT INTO paw_ledger(uid,ref,kind,item,delta,balance,ts) VALUES(?,?,?,?,?,?,?)',
        [$w['uid'],$ref,$kind,$item,$delta,$w['balance'],$now]);
}
function pawPairs(array $w): array {
    return query('SELECT pair_key FROM paw_bets WHERE uid=? AND day=?',[$w['uid'],$w['day']])->fetchAll(PDO::FETCH_COLUMN);
}
function pawView(array $w,?array $pairs=null): array {
    $pairs ??= pawPairs($w);
    return ['seq'=>(int)value('SELECT MAX(seq) FROM paw_ledger WHERE uid=?',[$w['uid']]),'balance'=>$w['balance'],'stamps'=>$w['stamps'],'opened'=>(bool)$w['opened'],
        'earned'=>$w['earned'],'bought'=>$w['bought'],'items'=>$w['items'],'bets'=>count($pairs),
        'craftVersion'=>1,'price'=>PAW_FISH_PRICE,'limit'=>PAW_FISH_LIMIT,'day'=>$w['day']];
}
function pawActivity(array &$w,string $action): int {
    $i=$w['actions'][$action] ?? 0;
    // Server-issued race rewards cannot be requested as wallet activities.
    $limits=PAW_ACTIVITIES+['raced'=>[4],'raceWin'=>[4]];
    $amount=min(24-$w['earned'],$limits[$action][$i] ?? 0);
    if ($amount>0) {
        $w['actions'][$action]=$i+1;
        $w['earned']+=$amount;
    }
    return $amount;
}
function pawBonus(int $q): int {
    return max(1,min(7,intdiv(8*(10000-$q),10000)));
}
function pawCanBet(array $pairs,string $pair): bool {
    global $config;
    return ($config['paw_arena_rewards']??true) && count($pairs)<2 && !in_array($pair,$pairs,true);
}
function pawReserve(array $m,int $uid,int $side,float $now): void {
    if (!pawCanBet(pawPairs(['uid'=>$uid,'day'=>battleDay($now)]),$m['pair_key'])) fail('爪币奖励名额已变化，请刷新后重新选择',409);
    $red=battleRead($m['header'])['odds'];
    query('INSERT INTO paw_bets(bout,uid,day,pair_key,bonus) VALUES(?,?,?,?,?)',
        [$m['id'],$uid,battleDay($now),$m['pair_key'],pawBonus($side===0?$red:10000-$red)]);
}
function pawPublish(string $id,float $now,string $kind): void {
    $bets=query('SELECT p.uid,p.bonus,s.payout FROM paw_bets p JOIN battle_seats s USING(bout,uid)
        WHERE p.bout=? AND p.award IS NULL',[$id])->fetchAll();
    foreach ($bets as $bet) {
        $w=pawLoad($bet['uid'],$now);
        $amount=2+($bet['payout']>0?$bet['bonus']:0);
        pawPost($w,'bout:'.$id,$kind,$id,$amount,$now);
        pawSave($w);
        query('UPDATE paw_bets SET award=? WHERE bout=? AND uid=?',[$amount,$id,$bet['uid']]);
    }
}

// No contestant identities are stored in or returned by the album.
function pawReports(int $uid,array $ids): array {
    if (!$ids) return [];
    $marks=implode(',',array_fill(0,count($ids),'?'));
    $rows=query("SELECT s.bout,s.stake,s.payout,b.reveal_at,b.winner=m.b AS blue,p.award
        FROM battle_seats s JOIN battle_matches m ON m.id=s.bout JOIN battle_bulletins b ON b.bout=s.bout
        LEFT JOIN paw_bets p ON p.bout=s.bout AND p.uid=s.uid
        WHERE s.uid=? AND s.bout IN ($marks) AND b.published IS NOT NULL
        ORDER BY b.reveal_at DESC",[$uid,...$ids])->fetchAll();
    $support=battleSupport(array_column($rows,'bout'));
    $reports=[];
    foreach ($rows as $r) {
        $id=$r['bout'];
        $totals=$support[$id]??[];
        $red=$totals['redFish']??0;
        $blue=$totals['blueFish']??0;
        $fans=($totals['redFans']??0)+($totals['blueFans']??0);
        $winning=$r['blue']?$blue:$red;
        $minority=$fans>=5 && $winning>0 && 10*$winning<=3*($red+$blue);
        $reports[]=['id'=>$id,'at'=>$r['reveal_at'],'winner'=>$r['blue'],'fish'=>$r['payout']-$r['stake'],
            'red'=>$red,'blue'=>$blue,'minority'=>$minority,'coins'=>$r['award']??0];
    }
    return $reports;
}

function pawCommand(int $uid,array $b,float $now): never {
    $w=pawLoad($uid,$now);
    $kind=$b['kind']??null;
    $item=$b['item']??null;
    $event=$b['event']??null;
    if ($kind==='history') {
        $cursor=$b['before']??PHP_INT_MAX;
        if (!is_int($cursor)||$cursor<1) fail('流水游标不正确');
        $entries=query('SELECT seq,kind,item,delta,balance,ts FROM paw_ledger WHERE uid=? AND seq<? AND delta<>0
            ORDER BY seq DESC LIMIT 100',[$uid,$cursor])->fetchAll();
        $recent=query('SELECT s.bout FROM battle_seats s JOIN battle_bulletins b ON b.bout=s.bout
            WHERE s.uid=? AND b.published IS NOT NULL ORDER BY b.reveal_at DESC LIMIT 12',[$uid])->fetchAll(PDO::FETCH_COLUMN);
        $saved=query("SELECT item FROM paw_ledger WHERE uid=? AND kind='collect' ORDER BY seq DESC LIMIT 100",[$uid])->fetchAll(PDO::FETCH_COLUMN);
        $frames=query("SELECT item FROM paw_ledger WHERE uid=? AND kind='frame' ORDER BY seq DESC LIMIT 100",[$uid])->fetchAll(PDO::FETCH_COLUMN);
        $saved=array_values(array_unique(array_merge($saved,$frames)));
        $reports=pawReports($uid,array_values(array_unique(array_merge($recent,$saved))));
        respond(['wallet'=>pawView($w),'entries'=>$entries,'reports'=>$reports,'saved'=>$saved,'frames'=>$frames]);
    }
    if (!is_string($kind)||!is_string($item)||!is_string($event)||!preg_match('/^[a-f0-9]{32}$/D',$event))
        fail('钱包请求参数错误');
    $old=row('SELECT kind,item,delta,balance FROM paw_ledger WHERE uid=? AND ref=?',[$uid,$event]);
    if ($old) {
        if ($old['kind']!==$kind||$old['item']!==$item) fail('订单内容不一致',409);
        respond(['wallet'=>pawView($w),'receipt'=>$old]);
    }
    $before=$w['earned'];
    $delta=0;
    if ($kind==='fish') {
        if (!in_array($item,['1','2','3'],true)) fail('请选择 1～3 条');
        $count=(int)$item;
        if ($count+$w['bought']>PAW_FISH_LIMIT) fail('超过今日购买额度',409);
        $delta=-PAW_FISH_PRICE*$count;
        if ($w['balance']<-$delta) fail('爪币不足',409);
        $w['bought']+=$count;
        query('UPDATE battle_accounts SET fish=fish+? WHERE uid=?',[$count,$uid]);
        battleBook($uid,'purchase',$event,$now,0,$count);
    } elseif ($kind==='buy'||$kind==='legacyUpgrade') {
        $base=str_starts_with($item,'up.') ? substr($item,3) : '';
        if ($base!=='') {
            if (!isset(PAW_UPGRADES[$base])) fail('商品不存在');
            // A pre-wallet desktop license stays local. An upgrade never grants the base item.
            if (isset(PAW_PRICES[$base]) && !in_array($base,$w['items'],true) && $kind!=='legacyUpgrade')
                fail('请先拥有对应家具',409);
            $price=PAW_UPGRADES[$base];
        } else {
            if ($kind!=='buy') fail('仅限旧版家具升级');
            $price=PAW_PRICES[$item]??PAW_THEMES[$item]??null;
            if ($price===null) fail('商品不存在');
        }
        if (in_array($item,$w['items'],true)) fail('已经拥有',409);
        $delta=-$price;
        $w['items'][]=$item;
    } elseif ($kind==='use' || $kind==='print') {
        // Materials and the photos themselves never leave the device. Only debit coins.
        if ($kind==='print') {
            if (!preg_match('/^[a-f0-9]{32}$/D',$item)) fail('照片编号不正确');
            $prior=row("SELECT kind,item,delta,balance FROM paw_ledger WHERE uid=? AND kind='print' AND item=?",[$uid,$item]);
            if ($prior) respond(['wallet'=>pawView($w),'receipt'=>$prior]);
            $delta=-12;
        } else {
            if (!isset(PAW_EFFECTS[$item])) fail('未知特效');
            $delta=-PAW_EFFECTS[$item];
        }
        if ($w['balance']<-$delta) fail('爪币不足',409);
    } elseif ($kind==='activity') {
        if ($item==='open') {
            if (!$w['opened']) { $w['opened']=1; $delta=12; }
        } elseif (isset(PAW_ACTIVITIES[$item])) {
            if (!$w['opened']) fail('请先打开小家',409);
            if ($item==='caught') $delta=pawActivity($w,'mouse');
            $delta+=pawActivity($w,$item);
        } else fail('未知活动');
    } elseif (in_array($kind,['collect','frame'],true)) {
        if (!preg_match('/^[a-f0-9]{32}$/D',$item)) fail('场次编号不正确');
        $report=pawReports($uid,[$item])[0]??null;
        if (!$report) fail('仅可收藏已揭晓且参与过的比赛',409);
        if (value('SELECT 1 FROM paw_ledger WHERE uid=? AND kind=? AND item=?',[$uid,$kind,$item])) fail('已经收藏或装裱',409);
        if ($kind==='collect') {
            if ($w['opened'] && battleDay($report['at'])===battleDay($now)) $delta=pawActivity($w,'play');
        } else {
            if (!value("SELECT 1 FROM paw_ledger WHERE uid=? AND kind='collect' AND item=?",[$uid,$item])) fail('请先收藏',409);
            $delta=-12;
        }
    } else fail('不支持的钱包操作');
    pawPost($w,$event,$kind,$item,$delta,$now);
    $receipt=['kind'=>$kind,'item'=>$item,'delta'=>$delta,'balance'=>$w['balance']];
    pawFinishActivity($w,$before,$now);
    respond(['wallet'=>pawView($w),'receipt'=>$receipt]);
}

function pawFinishActivity(array &$w,int $before,float $now): void {
    $uid=$w['uid'];
    if ($before<10 && $w['earned']>=10 && ++$w['stamps']===5) {
        $w['stamps']=0;
        pawPost($w,'stamp:'.$w['day'],'stamp','',20,$now);
    }
    pawSave($w);
}
