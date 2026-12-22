<?php
declare(strict_types=1);
require_once __DIR__.'/BattleRules.php';
require_once __DIR__.'/paw.php';
require_once __DIR__.'/lottery.php';
require_once __DIR__.'/breaker.php';

// Explicit phrases only. Keep short Latin terms separate from ordinary words
// (e.g. USB). Bump the version when editing the shared LAN dictionary.
const VISIT_WORDS_VERSION = 1;
const VISIT_WORDS = [
    '傻逼','傻比','傻屌','傻b','煞笔','傻叉','蠢货','蠢猪','白痴','脑残','智障东西',
    '狗东西','狗杂种','狗日的','狗娘养','王八蛋','贱人','贱货','婊子','臭婊','死全家','去死吧',
    '你去死','去死啊','你妈死','你妈逼','他妈的','妈了个','操你','草你妈','艹你妈','曹尼玛','操尼玛','草泥马','去你妈','你他妈','傻狗','死变态',
    '滚蛋','滚你','废物东西','你是废物','你是垃圾','垃圾东西','畜生东西',
    '傻屄','腦殘','賤人','賤貨','去你媽','他媽的','滾蛋','王八羔子',
    'sb','nmsl','cnm','tmd','fuck','fucking','bitch','asshole','motherfucker','shit','idiot'
];

function visitAbusive(mixed $message): bool {
    if (!is_string($message) || $message==='') return false;
    $text = strtolower(mb_convert_kana(mb_substr($message,0,40),'a','UTF-8'));
    $compact = preg_replace('/[^a-z0-9\x{4e00}-\x{9fff}]/u','',$text);
    $tokens = preg_split('/[^a-z0-9]+/',$text,-1,PREG_SPLIT_NO_EMPTY);
    foreach (VISIT_WORDS as $word) {
        if (preg_match('/^[a-z]+$/D',$word) ? in_array($word,$tokens,true) : str_contains($compact,$word)) return true;
    }
    return false;
}

// Called inside relayLock(): device replacement, unfriend, invitations and settlement
// are serialized by the same InnoDB lock. Nothing here may initiate another transaction.
function battleDay(float $now): int { return (int)floor(($now+28800)/86400); }
function battleJson(array $data): string { return json_encode($data, JSON_THROW_ON_ERROR|JSON_UNESCAPED_UNICODE); }
function battleRead(string $text): array { return json_decode($text,true,64,JSON_THROW_ON_ERROR); }

function battleBook(int $uid,string $kind,string $ref,float $now,int $xp=0,int $fish=0): void {
    query('INSERT INTO battle_ledger VALUES(?,?,?,?,?,?,?)',[$uid,$kind,$ref,battleDay($now),$now,$xp,$fish]);
}

function battleAccount(int $uid,float $now,bool $create=false): array {
    $p = row('SELECT * FROM battle_accounts WHERE uid=? FOR UPDATE',[$uid]);
    if (!$p && $create) {
        query('INSERT INTO battle_accounts(uid,updated) VALUES(?,?)',[$uid,$now]);
        $p = row('SELECT * FROM battle_accounts WHERE uid=? FOR UPDATE',[$uid]);
    }
    if (!$p) fail('请先连接新版小聚',409);
    $elapsed = max(0,$now-$p['updated']);
    $roam = max(0,min($now,$p['roam_until'])-$p['updated']);
    $p['stamina'] = min(100,$p['stamina']+($elapsed-0.6*$roam)/60);
    $p['updated'] = max($p['updated'],$now);
    $day = battleDay($now);
    if ($p['fish_day']<$day) {
        if ($p['fish']<5) battleBook($uid,'refill',(string)$day,$now,0,5-$p['fish']);
        $p['fish'] = max(5,$p['fish']);
        $p['fish_day'] = $day;
        query('UPDATE battle_accounts SET fish=?,fish_day=? WHERE uid=?',[$p['fish'],$day,$uid]);
    }
    return $p;
}

function battleSave(array $p): void {
    query('UPDATE battle_accounts SET power=?,xp=?,stamina=?,updated=?,roam_until=?,fish=?,wins=?,losses=? WHERE uid=?',
        [$p['power'],$p['xp'],$p['stamina'],$p['updated'],$p['roam_until'],$p['fish'],$p['wins'],$p['losses'],$p['uid']]);
    query('UPDATE cat_devices SET power=? WHERE user_id=? AND arena=1',[$p['power'],$p['uid']]);
}

function battleStats(array $p,float $now): array {
    $style = -1; // No account preference or pet default in formal bouts.
    $day = battleDay($now);
    $counts = row("SELECT SUM(kind='punch') punches,SUM(kind='abuse') abusive
        FROM battle_ledger WHERE uid=? AND day=? AND kind IN ('punch','abuse')",[$p['uid'],$day]);
    $punches = (int)$counts['punches'];
    $abusive = (int)$counts['abusive'];
    return BattleRules::stats($p['power'],(int)$p['stamina'],$style) + [
        'punchesToday'=>$punches,'abusiveToday'=>$abusive,
        'conductPenalty'=>BattleRules::conductPenalty($punches,$abusive),
        'conductUntil'=>($day+1)*86400-28800];
}

function battleAvailable(int $uid,int $day): int {
    return max(0,40-(int)value("SELECT SUM(xp) FROM battle_ledger WHERE uid=? AND day=? AND kind='fight'",[$uid,$day]));
}

function battleGrow(array &$p,string $source,string $event,float $now): void {
    if (!isset(BattleRules::BOND[$source]) || !preg_match('/^[a-zA-Z0-9_-]{8,64}$/D',$event)) fail('互动参数不正确');
    $uid = $p['uid'];
    if (value('SELECT 1 FROM battle_ledger WHERE uid=? AND kind=? AND ref=?',[$uid,$source,$event])) return;
    [$award,$cap,$interval] = BattleRules::BOND[$source];
    $day = battleDay($now);
    $summary = row("SELECT COUNT(IF(kind=?,1,NULL)) n, SUM(xp) total, MAX(IF(kind=?,ts,NULL)) last_ts
        FROM battle_ledger WHERE uid=? AND day=? AND kind IN ('visit','pet','catchToy','feed','music','claude','gift','focus')",
        [$source,$source,$uid,$day]);
    // Meals still count and restore stamina after the day's XP allowance runs out.
    $points = max(0,min($award,$cap-$summary['n']*$award,60-(int)$summary['total']));
    if (!$points && $source!=='feed') return;
    // Several meals in one poll share a timestamp. SQL round-tripping a DOUBLE
    // can otherwise turn a zero-length interval into a slightly negative one.
    if ($interval>0 && $summary['last_ts']!==null && $now-$summary['last_ts']<$interval) fail('互动过于频繁',429);
    $sealed = value("SELECT id FROM battle_matches WHERE phase IN ('picking','sealed') AND (a=? OR b=?) LIMIT 1",[$uid,$uid]);
    if ($sealed) {
        // Reserve the daily allowance and deduplicate immediately. Apply it after the result.
        battleBook($uid,$source,$event,$now,$points);
        query('INSERT INTO battle_pending VALUES(?,?,?,?,?)',[$uid,$source,$event,$sealed,$now]);
        return;
    }
    $xp = BattleRules::gain($p,$points);
    if ($source==='feed') $p['stamina'] = min(100,$p['stamina']+15);
    battleBook($uid,$source,$event,$now,$xp);
    battleSave($p);
}

function battleBusy(int $uid, string $except=''): bool {
    return (bool)value("SELECT 1 FROM battle_matches WHERE (a=? OR b=?) AND phase IN ('invite','picking','sealed','carInvite','carOpen','carLive') AND id<>? LIMIT 1",
        [$uid,$uid,$except]);
}

// The public quote (also used for payouts) must not reveal either private choice.
function battleOdds(array $fighters): int {
    [$a,$b] = $fighters;
    $gap = BattleRules::publicGap($a,$b);
    $reverse = $gap<0;
    if ($reverse) [$a,$b] = [$b,$a];
    $key = [BattleRules::ODDS_VERSION,0,0,abs($gap)];
    $v = value('SELECT odds FROM battle_odds WHERE version=? AND lhs=? AND rhs=? AND gap=?',$key);
    if (!$v) {
        $v = BattleRules::publicOdds($a,$b);
        query('INSERT INTO battle_odds VALUES(?,?,?,?,?)',[...$key,$v]);
    }
    return $reverse ? 10000-$v : $v;
}

function battleHeader(int $a,int $b,string $pair,float $now,string $except=''): array {
    if ($a===$b || value("SELECT status FROM cat_friends WHERE low_id=? AND high_id=?",[min($a,$b),max($a,$b)])!=='accepted')
        fail('正式赛仅限小聚好友',403);
    $last = value("SELECT MAX(accepted) FROM battle_matches WHERE pair_key=? AND phase IN ('picking','sealed','done')",[$pair]);
    if ($last && $last+600>$now) fail('与同一好友正式赛需间隔 10 分钟',409);
    $day = battleDay($now);
    $reward = value("SELECT COUNT(*) FROM battle_matches WHERE pair_key=? AND day=? AND phase='done'",[$pair,$day])<2;
    $profiles = [];
    foreach ([min($a,$b),max($a,$b)] as $uid) {
        if (battleBusy($uid,$except)) fail('已有待处理战书或比赛',409);
        $device = row("SELECT d.name,u.nickname FROM cat_devices d JOIN battle_accounts p ON p.uid=d.user_id AND p.token=d.token
            JOIN users u ON u.id=d.user_id WHERE p.uid=? AND p.ready=1 AND d.enabled=1 AND d.arena=1 AND d.door<>'antisocial'
            AND d.seen>? AND d.expires>?",[$uid,$now-35,$now]);
        if (!$device) fail('双方需在线、开启串门并支持新版正式赛',409);
        $p = battleAccount($uid,$now);
        if ($p['stamina']<15) fail('双方体力都要达到 15',409);
        $limit = $reward ? battleAvailable($uid,$day) : 0;
        if ($p['power']>=99) $limit = min($limit,max(0,(100-$p['power'])*150-$p['xp']));
        // A saved account preference never fills a match slot.
        $profiles[$uid] = battleStats($p,$now) + ['uid'=>$uid,'name'=>$device['name'] ?: $device['nickname'],
            'winXP'=>min(15,$limit),'loseXP'=>min(10,$limit)] + battleRead($p['card']);
    }
    $fighters = [$profiles[$a],$profiles[$b]];
    return ['rulesVersion'=>BattleRules::VERSION,'fighters'=>$fighters,'odds'=>battleOdds($fighters)];
}

// Settlement precedes playback. The public record follows the last frame of
// ArenaScript so neither rank nor a crown can spoil a match in progress.
function battleSchedule(array $m,array $report): void {
    $events = $report['events'];
    $ko = $report['endReason']==='ko';
    // Both clients replace the 4.4 s lead-in. Do not publish the winner during playback.
    $duration = (11.5 - 4.4) + $events[count($events)-1]['contactMs']/1000 + 0.28 + ($ko ? 1.6 : 0) + 3.2 + 0.8;
    $players = [$m['a'],$m['b']];
    query('INSERT INTO battle_bulletins(bout,winner,loser,ko,reveal_at) VALUES(?,?,?,?,?)',
        [$m['id'],$players[$report['winner']],$players[1-$report['winner']],(int)$ko,$m['deadline']+1.5+$duration]);
}

function battleWeek(float $now): int {
    return (int)floor(($now+288000)/604800)*604800-288000;
}

function battleChampion(int $week): int {
    return (int)value('SELECT uid FROM battle_weekly WHERE week_start=? AND wins>0 ORDER BY wins DESC,losses,uid LIMIT 1',[$week]);
}

// Called under the relay lock after ALL due bulletins, including delayed results.
// The week key is unique even if several pollers and cron arrive together.
function battleCloseWeeks(float $now): void {
    $weeks = query('SELECT DISTINCT week_start FROM battle_weekly
        WHERE week_start<? AND week_start>COALESCE((SELECT MAX(week_start) FROM battle_medals),0)
        ORDER BY week_start',[battleWeek($now)])->fetchAll(PDO::FETCH_COLUMN);
    foreach ($weeks as $week) {
        query('INSERT INTO battle_medals(week_start,uid,wins,losses)
            SELECT week_start,uid,wins,losses FROM battle_weekly WHERE week_start=? AND wins>0
            ORDER BY wins DESC,losses,uid LIMIT 1',[$week]);
    }
}

function battlePublishBets(string $id,float $now,string $kind='arena'): void {
    // Every settled stake counts, including bets without a paw reward.
    query('INSERT INTO battle_bet_podium(uid,profit,alias_code)
        SELECT uid,payout-stake,LEFT(SHA2(UUID(),256),8) FROM battle_seats WHERE bout=? AND stake>0
        ON DUPLICATE KEY UPDATE profit=profit+VALUES(profit)',[$id]);
    pawPublish($id,$now,$kind);
}

// Only an explicit join (read during registration/live) or a successful bet
// creates a spectator seat. The relay transaction includes the reveal and ledger.
function battleWatchDraw(string $id,float $at): void {
    $seats = query("SELECT s.uid FROM battle_seats s JOIN battle_matches m ON m.id=s.bout
        LEFT JOIN battle_ledger l ON l.uid=s.uid AND l.kind='watchFish' AND l.ref=s.bout
        WHERE s.bout=? AND s.uid NOT IN (m.a,m.b) AND m.phase='done' AND l.uid IS NULL
        ORDER BY s.uid",[$id])->fetchAll(PDO::FETCH_COLUMN);
    foreach ($seats as $uid) {
        $fish = random_int(0,2);
        battleAccount($uid,$at); // Daily refill precedes the bonus across midnight.
        battleBook($uid,'watchFish',$id,$at,0,$fish); // Zero is a completed draw too.
        if ($fish) query('UPDATE battle_accounts SET fish=fish+? WHERE uid=?',[$fish,$uid]);
    }
}

function battlePublish(float $now): void {
    // relayLock serializes publishers. The unique bout and the published flag
    // make repeated polls and concurrent observers see one award per fight.
    $due = query('SELECT b.bout,b.winner,b.loser,b.reveal_at,m.header FROM battle_bulletins b
        JOIN battle_matches m ON m.id=b.bout WHERE b.published IS NULL AND b.reveal_at<=?
        ORDER BY b.reveal_at,b.bout FOR UPDATE',[$now])->fetchAll();
    foreach ($due as $m) {
        $week = battleWeek($m['reveal_at']);
        $before = battleChampion($week);
        foreach (['winner','loser'] as $role) {
            $col = $role==='winner' ? 'wins' : 'losses';
            query("INSERT INTO battle_weekly(week_start,uid,$col) VALUES(?,?,1)
                ON DUPLICATE KEY UPDATE $col=$col+1",[$week,$m[$role]]);
            query("INSERT INTO battle_podium(uid,alias_code,$col)
                VALUES(?,COALESCE((SELECT alias_code FROM battle_bet_podium WHERE uid=?),?),1)
                ON DUPLICATE KEY UPDATE $col=$col+1",[$m[$role],$m[$role],bin2hex(random_bytes(4))]);
        }
        battlePublishBets($m['bout'],$now);
        if (!empty(battleRead($m['header'])['watchDraw'])) battleWatchDraw($m['bout'],$m['reveal_at']);
        $champ = battleChampion($week);
        query('UPDATE battle_bulletins SET published=?,champion=?,crowned=? WHERE bout=?',
            [$now,$champ,(int)($champ!==$before),$m['bout']]);
    }
    battleCloseWeeks($now);
}

function battleStandings(int $uid,float $now): array {
    $week = battleWeek($now);
    $season = ['weekStart'=>$week,'medals'=>query('SELECT week_start AS weekStart,wins,losses FROM battle_medals
        WHERE uid=? ORDER BY week_start DESC',[$uid])->fetchAll()];
    $top = query('SELECT uid,wins,losses FROM battle_weekly WHERE week_start=?
        ORDER BY wins DESC,losses,uid LIMIT 20',[$week])->fetchAll();
    $bets = query('SELECT uid,profit FROM battle_bet_podium ORDER BY profit DESC,uid LIMIT 20')->fetchAll();
    $total = count($bets);
    if ($total===20) {
        $total = (int)value('SELECT COUNT(*) FROM battle_bet_podium');
        if ($total>20) $bets[] = row('SELECT uid,profit FROM battle_bet_podium ORDER BY profit,uid DESC LIMIT 1');
    }
    $board = ['rows'=>[],'total'=>$total,'myRank'=>0,'myProfit'=>0];
    if (!$top && !$bets) return $season + ['leaders'=>[],'myRank'=>0,'bulletins'=>[],'betBoard'=>$board];
    if ($total>20 && !in_array($uid,array_column($bets,'uid'),true)) {
        $me = row('SELECT profit,1+(SELECT COUNT(*) FROM battle_bet_podium p
            WHERE p.profit>me.profit OR (p.profit=me.profit AND p.uid<me.uid)) AS place
            FROM battle_bet_podium me WHERE me.uid=?',[$uid]);
        $board['myRank'] = (int)($me['place'] ?? 0);
        $board['myProfit'] = (int)($me['profit'] ?? 0);
    }
    $rank = (int)value('SELECT 1+(SELECT COUNT(*) FROM battle_weekly p
        WHERE p.week_start=me.week_start AND (p.wins>me.wins OR (p.wins=me.wins AND (p.losses<me.losses OR (p.losses=me.losses AND p.uid<me.uid)))
        )) FROM battle_weekly me WHERE me.week_start=? AND me.uid=?',[$week,$uid]);
    $recent = query('SELECT bout,winner,loser,ko,champion,crowned,reveal_at FROM battle_bulletins
        WHERE published IS NOT NULL AND reveal_at>=? AND reveal_at>? ORDER BY reveal_at,bout',[$week,$now-90])->fetchAll();
    $ids = array_merge(array_column($top,'uid'),array_column($bets,'uid'));
    foreach ($recent as $m) array_push($ids,$m['winner'],$m['loser'],$m['champion']);
    $ids = array_values(array_unique($ids));
    $marks = implode(',',array_fill(0,count($ids),'?'));
    // Resolve privacy at read time, including for queued announcements. Never
    // send account IDs, match access keys or a private profile to strangers.
    $names = [];
    $championPeer = null;
    $people = query("SELECT u.id AS uid,COALESCE(p.alias_code,g.alias_code) AS alias_code,
        u.nickname,d.name,v.visibility,f.status FROM users u
        LEFT JOIN battle_podium p ON p.uid=u.id LEFT JOIN battle_bet_podium g ON g.uid=u.id
        LEFT JOIN cat_devices d ON d.user_id=u.id LEFT JOIN cat_profiles v ON v.user_id=u.id
        LEFT JOIN cat_friends f ON f.low_id=LEAST(?,u.id) AND f.high_id=GREATEST(?,u.id)
        WHERE u.id IN ($marks)",[$uid,$uid,...$ids]);
    foreach ($people as $person) {
        $known = $person['uid']===$uid || $person['status']==='accepted' || $person['visibility']==='public';
        if ($person['status']==='accepted' && $person['uid']===($top[0]['uid'] ?? null)) $championPeer = $person['uid'];
        $names[$person['uid']] = $known ? ($person['name'] ?: $person['nickname']) : '隐身猫·'.$person['alias_code'];
    }
    $leaders = $bulletins = [];
    foreach ($top as $p) {
        $leaders[] = ['name'=>$names[$p['uid']],'wins'=>$p['wins'],'losses'=>$p['losses'],'mine'=>$p['uid']===$uid];
    }
    foreach ($bets as $index=>$p) {
        $place = $index===20 ? $total : $index+1;
        if ($p['uid']===$uid) {
            $board['myRank'] = $place;
            $board['myProfit'] = $p['profit'];
        }
        $board['rows'][] = ['rank'=>$place,'name'=>$names[$p['uid']],'profit'=>$p['profit'],'mine'=>$p['uid']===$uid];
    }
    foreach ($recent as $m) {
        $bulletins[] = ['key'=>substr(hash('sha256',$m['bout']),0,24),'winner'=>$names[$m['winner']],
            'loser'=>$names[$m['loser']],'champion'=>$names[$m['champion']],'crowned'=>(bool)$m['crowned'],
            'ko'=>(bool)$m['ko'],'at'=>$m['reveal_at']];
    }
    return $season + ['leaders'=>$leaders,'championPeer'=>$championPeer,'myRank'=>$rank,'bulletins'=>$bulletins,'betBoard'=>$board];
}

function battleSettle(array $m): void {
    $id = $m['id'];
    $at = $m['deadline'];
    $report = json_decode($m['report'] ?? '',true);
    $header = battleRead($m['header']);
    if (!in_array($report['winner'] ?? null,[0,1],true) || empty($report['events'])) {
        // Never re-roll a lost result. Void the match and return the original stake once.
        foreach (query('SELECT uid,stake FROM battle_seats WHERE bout=? AND stake>0',[$id])->fetchAll() as $seat) {
            query('UPDATE battle_accounts SET fish=fish+? WHERE uid=?',[$seat['stake'],$seat['uid']]);
            battleBook($seat['uid'],'refund',$id,$at,0,$seat['stake']);
        }
        query('DELETE FROM paw_bets WHERE bout=?',[$id]);
        query("UPDATE battle_matches SET phase='void' WHERE id=?",[$id]);
        return;
    }
    $awards = [];
    foreach ([$m['a'],$m['b']] as $i=>$uid) {
        $p = battleAccount($uid,$at);
        $won = $report['winner']===$i;
        $p[$won?'wins':'losses']++;
        $p['stamina'] = max(0,$p['stamina']-($won?20:30));
        $xp = BattleRules::gain($p,$header['fighters'][$i][$won?'winXP':'loseXP']);
        battleBook($uid,'fight',$id,$m['accepted'],$xp);
        battleSave($p);
        $awards[] = ['xp'=>$xp,'stamina'=>(int)$p['stamina'],'power'=>$p['power']];
    }
    foreach (query('SELECT * FROM battle_seats WHERE bout=? AND stake>0',[$id])->fetchAll() as $seat) {
        $uid = $seat['uid'];
        $odds = $seat['side']===0 ? $header['odds'] : 10000-$header['odds'];
        $payout = $seat['side']===$report['winner'] ? intdiv(10000*$seat['stake'],$odds) : 0;
        query('UPDATE battle_seats SET payout=? WHERE bout=? AND uid=?',[$payout,$id,$uid]);
        query('UPDATE battle_accounts SET fish=fish+? WHERE uid=?',[$payout,$uid]);
        battleBook($uid,'payout',$id,$at,0,$payout);
    }
    query("UPDATE battle_matches SET phase='done',settlement=? WHERE id=? AND phase='sealed'",[battleJson($awards),$id]);
    battleSchedule($m,$report);
}


// Called under a row lock. Replace both slots, including unfinished legacy picks.
function battleSeal(array $m,array $header,float $at): void {
    if ($m['phase']==='picking') $header['odds']=battleOdds($header['fighters']);
    $header['fighters'] = BattleRules::drawStyles($header['fighters']);
    $header['randomStyles'] = true;
    $header['openArena'] = true;
    $header['watchDraw'] = true;
    $watchers = value("SELECT 1 FROM battle_accounts p JOIN cat_devices d ON d.token=p.token
        WHERE p.uid NOT IN (?,?) AND d.seen>? AND d.expires>? AND d.arena=1 LIMIT 1",
        [$m['a'],$m['b'],$at-35,$at]);
    $report = BattleRules::fight($header['fighters']);
    $accepted = $m['phase']==='invite' ? $at : $m['accepted'];
    query("UPDATE battle_matches SET phase='sealed',header=?,report=?,accepted=?,day=?,deadline=?
        WHERE id=? AND phase IN ('invite','picking')",
        [battleJson($header),battleJson($report),$accepted,battleDay($accepted),$at+($watchers ? 45 : 0),$m['id']]);
}

function battleTick(float $now): void {
    breakerTick($now);
    query("UPDATE battle_matches SET phase='expired' WHERE phase='invite' AND deadline<=?",[$now]);
    $picks = query("SELECT * FROM battle_matches WHERE phase='picking' ORDER BY deadline FOR UPDATE");
    foreach ($picks->fetchAll() as $m) battleSeal($m,battleRead($m['header']),$now);
    $due = query("SELECT * FROM battle_matches WHERE phase='sealed' AND deadline<=? ORDER BY deadline FOR UPDATE",[$now])->fetchAll();
    foreach ($due as $match) {
        battleSettle($match);
        $pending = query('SELECT p.*,l.xp FROM battle_pending p JOIN battle_ledger l USING(uid,kind,ref)
            WHERE p.bout=? ORDER BY p.ts',[$match['id']])->fetchAll();
        foreach ($pending as $event) {
            $p = battleAccount($event['uid'],$match['deadline']);
            $xp = BattleRules::gain($p,$event['xp']);
            if ($event['kind']==='feed') $p['stamina'] = min(100,$p['stamina']+15);
            query('UPDATE battle_ledger SET xp=? WHERE uid=? AND kind=? AND ref=?',
                [$xp,$event['uid'],$event['kind'],$event['ref']]);
            battleSave($p);
        }
        if ($pending) query('DELETE FROM battle_pending WHERE bout=?',[$match['id']]);
    }
    battlePublish($now);
}

// Resolve both sides of all current bouts in a single lookup per poll.
function battleAudience(int $uid,array $ids): array {
    $ids = array_values(array_unique($ids));
    if (!$ids) return [];
    $marks = implode(',',array_fill(0,count($ids),'?'));
    $access = [];
    foreach (query("SELECT u.id,f.status,p.visibility FROM users u
        LEFT JOIN cat_friends f ON f.low_id=LEAST(?,u.id) AND f.high_id=GREATEST(?,u.id)
        LEFT JOIN cat_profiles p ON p.user_id=u.id WHERE u.id IN ($marks)",[$uid,$uid,...$ids]) as $r) {
        $access[$r['id']] = $r['status']==='accepted' ? 'friend' : $r['visibility'];
    }
    return $access;
}

function battleView(array $m,int $uid,bool $full,?array $access=null): array {
    $v = ['id'=>$m['id'],'phase'=>$m['phase'],'deadline'=>$m['deadline']] + battleRead($m['header']);
    // A spectator may be a stranger. Recheck privacy on every poll/read/bet,
    // including after friendship revocation. Side indices remain stable.
    if (!in_array($uid,array_column($v['fighters'],'uid'),true)) {
        $access ??= battleAudience($uid,array_column($v['fighters'],'uid'));
        foreach ($v['fighters'] as $i=>$f) {
            $visibility = $access[$f['uid']] ?? 'private';
            if ($visibility==='friend') continue;
            $v['fighters'][$i]['uid'] = -1-$i;
            if ($visibility==='public') continue;
            $v['fighters'][$i] = ['uid'=>-1-$i,'name'=>$i===0 ? '隐身猫·红' : '隐身猫·蓝',
                'breed'=>'','coat'=>'','eye'=>'','petID'=>'','accessory'=>''] +
                array_intersect_key($f,array_flip(['power','style','stamina','winXP','loseXP']));
        }
    }
    // V2 decoders require an integer style. -1 means concealed, even in replay.
    foreach ($v['fighters'] as $i=>$f) {
        if ($f['uid']===$uid) continue;
        $v['fighters'][$i]['style'] = -1;
        foreach (['atk200','def200','speed','crit','evade','punchesToday','abusiveToday','conductPenalty','conductUntil'] as $field) unset($v['fighters'][$i][$field]);
    }
    if ($m['phase']==='done') {
        $v['playAt'] = $m['deadline']+1.5;
        if ($full) {
            $report = battleRead($m['report']);
            unset($report['rolls']);
            $v['report'] = $report;
            $v['awards'] = battleRead($m['settlement']);
        }
    }
    $seat = $full ? row('SELECT side,stake,payout FROM battle_seats WHERE bout=? AND uid=?',[$m['id'],$uid])
        : ($m['uid']===null ? null : array_intersect_key($m,array_flip(['side','stake','payout'])));
    if (!empty($v['watchDraw']) && $uid!==$m['a'] && $uid!==$m['b']) {
        $v['watchJoined'] = $seat!==null;
        if ($seat && $m['phase']==='done') {
            $fish = $full ? value("SELECT fish FROM battle_ledger WHERE uid=? AND kind='watchFish' AND ref=?",[$uid,$m['id']])
                          : $m['watch_fish'];
            if (is_int($fish)) $v['watchFish'] = $fish;
        }
    }
    $v += $seat ?? ['side'=>null,'stake'=>0,'payout'=>0];
    return $v;
}

// Authenticated sender only. A lost poll response can replay the same batch.
// During blind selection and betting, defer stamina changes. Conduct can affect only future matches.
function battleEfforts(array &$p, mixed $events, float $now): array {
    if (!is_array($events) || count($events)>8) fail('对战记录不正确');
    if (!$events) return [];
    $uid = $p['uid'];
    $sealed = value("SELECT 1 FROM battle_matches WHERE phase IN ('picking','sealed') AND (a=? OR b=?) LIMIT 1",[$uid,$uid]);
    $ack = [];
    foreach ($events as $event) {
        if (!is_object($event) || !is_string($event->event ?? null) ||
            !preg_match('/^[a-f0-9]{32}$/D',$event->event)) fail('互动记录不正确');
        $ref = $event->event;
        // LAN reports name only the authenticated caller's action. A delayed
        // or replayed batch must never apply yesterday's conduct to a new day.
        if (in_array($event->kind ?? null,['punch','abuse'],true)
            && is_int($event->day ?? null) && count((array)$event)===3) {
            if ($event->day===battleDay($now) &&
                !value('SELECT 1 FROM battle_ledger WHERE uid=? AND kind=? AND ref=?',[$uid,$event->kind,$ref]))
                battleBook($uid,$event->kind,$ref,$now);
            $ack[] = $ref;
            continue;
        }
        if (($event->kind ?? null)==='feed' && count((array)$event)===2) {
            if ($sealed) continue;
            // Same cap, XP and deduplication as the legacy grow command.
            battleGrow($p,'feed',$ref,$now);
            $ack[] = $ref;
            continue;
        }
        if (count((array)$event)!==3 || !in_array($event->kind ?? null,['casual','duel'],true)
            || !is_bool($event->won ?? null)) fail('对战记录不正确');
        if (!value("SELECT 1 FROM battle_ledger WHERE uid=? AND kind='effort' AND ref=?",[$uid,$ref])) {
            if ($sealed) continue;
            $cost = ($event->kind==='duel' ? 20 : 10) + ($event->won ? 0 : 10);
            $p['stamina'] = max(0,$p['stamina']-$cost);
            battleBook($uid,'effort',$ref,$now);
        }
        $ack[] = $ref;
    }
    return $ack;
}

// Appearance travels to both fighters and spectators. Keep it bounded and
// reject invalid geometry before any client tries to draw a remote cat.
function battlePetSpec(mixed $spec,string $id): ?array {
    if (!is_object($spec) || $id === '' || ($spec->id ?? null) !== $id
        || strlen(battleJson((array)$spec)) > 4096) return null;
    $keys = ['id','name','style','main','secondary','accent','eye','eye2','innerEar','nose',
             'tricolor','whiteFace','whiteLegs','seatedForm','faceStyle'];
    $out = array_intersect_key((array)$spec,array_flip($keys));
    foreach ($out as $value) if (!is_string($value) && !is_bool($value)) return null;
    $limits = ['earSize'=>[0.5,2],'bodyWidth'=>[0.5,1.6],'tailWidth'=>[0.5,1.8],
               'headWidth'=>[0.7,1.5],'earFlare'=>[-0.3,0.9],'eyeScale'=>[0.6,1.5],
               'headSize'=>[0.65,1.35],'limbWidth'=>[0.5,1.5]];
    $shape = $spec->shape ?? null;
    if (is_object($shape)) {
        foreach ($limits as $key => [$min,$max]) {
            if (!isset($shape->$key)) continue;
            $v = $shape->$key;
            if ((!is_int($v) && !is_float($v)) || $v < $min || $v > $max) return null;
            $out['shape'][$key] = $v;
        }
        foreach (['earStyle','headShape','fluffy','curlyWhiskers','wavyCoat'] as $key) {
            $v = $shape->$key ?? null;
            if (is_string($v) || is_bool($v)) $out['shape'][$key] = $v;
        }
    }
    return $out;
}

// The primary key (bout,uid) gives one stake per spectator. Never expose
// viewers' identities. Batch the current page to avoid a query per bout.
function battleSupport(array $ids): array {
    if (!$ids) return [];
    $marks = implode(',',array_fill(0,count($ids),'?'));
    $counts = [];
    foreach (query("SELECT bout,side,COUNT(*) AS fans,SUM(stake) AS fish
        FROM battle_seats WHERE bout IN ($marks) AND stake>0 GROUP BY bout,side",$ids) as $r) {
        $side = $r['side']===0 ? 'red' : 'blue';
        $counts[$r['bout']][$side.'Fans'] = (int)$r['fans'];
        $counts[$r['bout']][$side.'Fish'] = (int)$r['fish'];
    }
    return $counts;
}

function battlePoll(array $d,array $b,float $now): ?array {
    $uid = $d['id'];
    if (($b['battleVersion'] ?? 0)!==2) {
        if (!empty($d['token'])) query("UPDATE battle_accounts SET ready=0 WHERE uid=? AND ready=1",[$uid]);
        return null;
    }
    battleTick($now);
    $lottery = [];
    if (($b['lotteryVersion'] ?? 0) === 1) {
        lotteryTick($now, $uid);
        $lottery = ['lottery'=>lotteryView($uid, battleDay($now))];
    }
    $card = [];
    foreach (['breed','coat','eye','petID','accessory'] as $field) {
        $s = $b['card']->$field ?? '';
        if (!is_string($s) || mb_strlen($s)>64) fail('猫咪名片不正确');
        $card[$field] = $s;
    }
    // Freeze only visual fields. Nothing in the optional spec affects battleStats.
    $spec = battlePetSpec($b['card']->petSpec ?? null,$card['petID']);
    if ($spec !== null) $card['petSpec'] = $spec;
    $card['siameseSanta'] = ($b['card']->siameseSanta ?? null) === true;
    $wounds = $b['card']->injuries ?? [];
    $card['injuries'] = is_array($wounds) ? array_values(array_filter(array_slice($wounds,0,8),
        fn($w) => is_string($w) && strlen($w) <= 48)) : [];
    $p = battleAccount($uid,$now,true);
    $effortAck = battleEfforts($p,$b['efforts'] ?? [],$now);
    $breaker=($b['breakerVersion']??null)===1 && ($b['pawVersion']??0)===1 && breakerNode()!==null;
    if ($breaker) $card['breaker']=1;
    $p['card'] = battleJson($card);
    // Local desktop wandering has no relay channel. New clients signal both
    // transitions immediately and renew within 15 s. Bound a lost stop signal.
    $lease = ($b['adaptiveSync'] ?? null)===1 ? 20 : 5;
    $p['roam_until'] = ($b['roaming'] ?? false)===true ? $now+$lease : 0;
    $ready = $b['enabled'] && $b['arena'] && $b['door']!=='antisocial';
    // Persist the heartbeat and regenerated stamina together. The device power
    // is published by poll() after all growth/settlement has completed.
    query('UPDATE battle_accounts SET token=?,ready=?,card=?,stamina=?,updated=?,roam_until=? WHERE uid=?',
        [$d['token'],(int)$ready,$p['card'],$p['stamina'],$p['updated'],$p['roam_until'],$uid]);
    // First online meeting, including after a day rollover.
    $meeting = 'meeting_'.battleDay($now);
    if (!value("SELECT 1 FROM battle_ledger WHERE uid=? AND kind='visit' AND ref=?",[$uid,$meeting])) {
        battleGrow($p,'visit',$meeting,$now);
        $p = battleAccount($uid,$now);
    }
    $matches = [];
    $wallet=null;
    if (($b['pawVersion']??0)===1) {
        $w=pawLoad($uid,$now);
        $pairs=pawPairs($w);
        $wallet=pawView($w,$pairs);
    }
    // Publish active bouts without creating a permanent seat for every polling account.
    $rows = query("SELECT m.id,m.phase,m.header,m.deadline,m.a,m.b,s.uid,s.side,s.stake,s.payout,b.reveal_at,b.winner,
               p.bout AS reserved,p.award,l.fish AS watch_fish
        FROM battle_matches m LEFT JOIN battle_seats s ON s.bout=m.id AND s.uid=?
        LEFT JOIN battle_ledger l ON l.uid=s.uid AND l.kind='watchFish' AND l.ref=s.bout
        LEFT JOIN paw_bets p ON p.bout=m.id AND p.uid=s.uid
        LEFT JOIN battle_bulletins b ON b.bout=m.id
        WHERE (m.phase IN ('invite','picking') AND s.uid IS NOT NULL) OR m.phase='sealed'
           OR (m.phase='done' AND m.deadline>? AND (b.reveal_at>? OR
               (s.uid IS NOT NULL AND (m.deadline>? OR b.reveal_at>?))))
        ORDER BY (m.a=? OR m.b=?) DESC,COALESCE(s.stake,0) DESC,m.deadline DESC LIMIT 12",
        [$uid,$now-60,$now,$now-30,$now-12,$uid,$uid])->fetchAll();
    $support = battleSupport(array_column($rows,'id'));
    $access = battleAudience($uid,array_merge(array_column($rows,'a'),array_column($rows,'b')));
    foreach ($rows as $m) {
        if ($m['uid']===null && empty(battleRead($m['header'])['openArena'])) continue;
        $v = battleView($m,$uid,false,$access);
        if (in_array($m['phase'],['sealed','done'],true)) {
            $v['support'] = ($support[$m['id']] ?? []) +
                ['redFans'=>0,'blueFans'=>0,'redFish'=>0,'blueFish'=>0];
        }
        if ($m['reveal_at']!==null) {
            $v['endsAt'] = $m['reveal_at'];
            // A done ticket exists before the opening animation. Reveal the
            // result card only once playback has finished, never at seal time.
            if ($now >= $m['reveal_at']) $v['winnerSide'] = $m['winner']===$m['a'] ? 0 : 1;
        }
        if ($wallet && in_array($m['phase'],['sealed','done'],true) && $m['a']!==$uid && $m['b']!==$uid) {
            $pair=min($m['a'],$m['b']).'-'.max($m['a'],$m['b']);
            $v['pawEligible']=$m['reserved']!==null || (!$v['stake'] && $m['phase']==='sealed' &&
                pawCanBet($pairs,$pair));
            if (isset($v['winnerSide'])) $v['pawReward']=$m['award']??0;
        }
        $matches[] = $v;
    }
    $last = value("SELECT id FROM battle_matches WHERE (a=? OR b=?) AND phase='done' ORDER BY accepted DESC LIMIT 1",[$uid,$uid]);
    $fed = (int)value("SELECT COUNT(*) FROM battle_ledger WHERE uid=? AND day=? AND kind='feed'",[$uid,battleDay($now)]);
    // Only reuse a short-lived snapshot from this viewer. Any newly published
    // fight or race must invalidate it even during rapid spectator polling.
    $since = $b['standingsSince'] ?? null;
    $reuse = (is_int($since) || is_float($since)) && $since>$now-10 && $since<$now && $since>=battleWeek($now)
        && !value('SELECT 1 FROM battle_bulletins WHERE published>=? LIMIT 1',[$since])
        && !value("SELECT 1 FROM battle_matches WHERE phase='carDone' AND deadline>=? LIMIT 1",[$since]);
    $standings = $reuse ? ['reuseStandings'=>true] : battleStandings($uid,$now);
    // Direct visits apply the same dictionary locally. Never upload LAN text.
    $rules = [];
    if (isset($b['conductVersion']) && $b['conductVersion']!==VISIT_WORDS_VERSION) {
        $rules = ['conductVersion'=>VISIT_WORDS_VERSION,'conductWords'=>VISIT_WORDS];
    }
    return battleStats($p,$now) + $rules + $standings + $lottery + ['randomStyles'=>true,'roamLease'=>$lease,'wallet'=>$wallet,'breaker'=>$breaker?breakerPoll($uid,$w,$pairs,$p['fish'],$now):null,'effortAck'=>$effortAck,'fedToday'=>$fed,
        'xp'=>$p['xp'],'need'=>BattleRules::threshold($p['power']),'fish'=>$p['fish'],
        'wins'=>$p['wins'],'losses'=>$p['losses'],'matches'=>$matches,'last'=>$last ?: null,'now'=>$now,'source'=>$p['source']];
}

function battleCommand(array $d,array $b,float $now): never {
    $op = $b['op'] ?? '';
    $fields = ['lottery'=>['action','day','number','event','before'],'breaker'=>['action','peer','car','id','stake','side'],'challenge'=>['peer'],'accept'=>['id'],'decline'=>['id'],'read'=>['id'],
        'paw'=>['kind','item','event','before'],'bet'=>['id','side','stake','paw'],'grow'=>['source','event']];
    if (!is_string($op) || !isset($fields[$op]) || array_diff(array_keys($b),['op',...$fields[$op]])) fail('不支持的比赛参数');
    $uid = $d['id'];
    battleTick($now);
    $p = battleAccount($uid,$now);
    if ($p['token']!==$d['token']) fail('请先连接新版小聚',409);
    if ($op==='lottery') lotteryCommand($uid,$b,$now);
    if ($op==='breaker') breakerCommand($d,$b,$now);
    if ($op==='paw') pawCommand($uid,$b,$now);
    if ($op==='grow') {
        if (!is_string($b['source'] ?? null) || !is_string($b['event'] ?? null)) fail('互动参数不正确');
        if ($d['seen']<$now-35) fail('请先上线',409);
        battleGrow($p,$b['source'],$b['event'],$now);
        respond(['ok'=>true]);
    }
    if ($op==='challenge') {
        $peer = $b['peer'] ?? null;
        if (!is_int($peer) || $peer<=0) fail('请选择好友');
        $pair = min($peer,$uid).'-'.max($peer,$uid);
        $header = battleHeader($uid,$peer,$pair,$now);
        $id = bin2hex(random_bytes(16));
        query("INSERT INTO battle_matches(id,a,b,pair_key,phase,deadline,header) VALUES(?,?,?,?,'invite',?,?)",
            [$id,$uid,$peer,$pair,$now+30,battleJson($header)]);
        query('INSERT INTO battle_seats(bout,uid) VALUES(?,?),(?,?)',[$id,$uid,$id,$peer]);
    } else {
        $id = $b['id'] ?? null;
        if (!is_string($id) || !preg_match('/^[0-9a-f]{32}$/D',$id)) fail('场次不正确');
        $m = row('SELECT m.* FROM battle_matches m JOIN battle_seats s ON s.bout=m.id WHERE m.id=? AND s.uid=? FOR UPDATE',[$id,$uid]);
        if ($m && str_starts_with($m['phase'],'car')) fail('请从战车工坊打开',409);
        if (!$m && in_array($op,['read','bet'],true)) {
            // Register only on engagement. An invitation, an archived fight or a
            // legacy private match cannot be opened just by knowing its ID.
            $m = row("SELECT m.* FROM battle_matches m LEFT JOIN battle_bulletins b ON b.bout=m.id
                WHERE m.id=? AND (m.phase='sealed' OR (m.phase='done' AND b.reveal_at>?)) FOR UPDATE",[$id,$now]);
            if (!$m || empty(battleRead($m['header'])['openArena'])) fail('未找到你的比赛',404);
            query('INSERT INTO battle_seats(bout,uid) VALUES(?,?)',[$id,$uid]);
        }
        if (!$m) fail('未找到你的比赛',404);
        if ($op==='decline' && $m['phase']==='invite') {
            query("UPDATE battle_matches SET phase='declined' WHERE id=?",[$id]);
        } elseif ($op==='accept') {
            if ($uid!==$m['b']) fail('只有被挑战者可以应战',403);
            if ($m['phase']==='invite') {
                $a = $m['a'];
                $header = battleHeader($a,$uid,$m['pair_key'],$now,$id);
                battleSeal($m,$header,$now);
                battleTick($now);
            }
        } elseif ($op==='bet') {
            $side = $b['side'] ?? null;
            $stake = $b['stake'] ?? null;
            if (!in_array($side,[0,1],true) || !is_int($stake) || $stake<1 || $stake>5) fail('只能单边押 1～5 条');
            if ($uid===$m['a'] || $uid===$m['b']) fail('参赛者不能押注',403);
            $old = row('SELECT * FROM battle_seats WHERE bout=? AND uid=?',[$id,$uid]);
            if ($old['stake']>0) {
                if ($old['stake']!==$stake || $old['side']!==$side) fail('本场已押注',409);
            } else {
                if ($m['phase']!=='sealed' || $now>=$m['deadline']) fail('已封盘',409);
                if ($stake>$p['fish']) fail('鱼干不足',409);
                if (isset($b['paw']) && !is_bool($b['paw'])) fail('奖励选项错误');
                if ($b['paw']??false) pawReserve($m,$uid,$side,$now);
                query('UPDATE battle_seats SET side=?,stake=? WHERE bout=? AND uid=?',[$side,$stake,$id,$uid]);
                query('UPDATE battle_accounts SET fish=fish-? WHERE uid=?',[$stake,$uid]);
                battleBook($uid,'stake',$id,$now,0,-$stake);
            }
        }
    }
    $m = row('SELECT * FROM battle_matches WHERE id=?',[$id]);
    respond(['now'=>microtime(true),'match'=>battleView($m,$uid,true)]);
}
