<?php
declare(strict_types=1);
require_once __DIR__.'/BattleRules.php';

function verify(bool $ok): void {
    if (!$ok) throw new RuntimeException('failed at '.debug_backtrace(DEBUG_BACKTRACE_IGNORE_ARGS,1)[0]['line']);
}
$p = ['power'=>29,'xp'=>40];
verify(BattleRules::gain($p,60)===60 && $p===['power'=>30,'xp'=>50]);
$p = ['power'=>99,'xp'=>148];
verify(BattleRules::gain($p,15)===2 && $p===['power'=>100,'xp'=>0]);
verify(BattleRules::gain($p,10)===0);
$even = BattleRules::stats(50,100,0);
verify(BattleRules::odds([$even,$even])===5000);
$seed = 42;
$random = static function(int $lo,int $hi) use (&$seed): int {
    $seed = ($seed*48271)%2147483647;
    return intdiv($seed*($hi+1),2147483647);
};
$ends = $actions = [];
$wins = 0;
for ($i=0; $i<10000; $i++) {
    $f = $i<5000 ? [$even,$even] : [BattleRules::stats(1+$i%100,15+$i%86,$i%4),
                                     BattleRules::stats(100-$i%100,100-$i%86,($i>>2)%4)];
    $r = BattleRules::fight($f,$random);
    if ($i<5000) $wins += 1-$r['winner'];
    $hp = [100,100];
    $last = 4399;
    $ends[$r['endReason']] = true;
    $used = [];
    foreach ($r['events'] as $j=>$e) {
        $m = $e['actionId'];
        $actions[$m] = true;
        verify(min($hp)>0 && $e['seq']===$j && $e['startMs']>$last);
        verify(array_sum(array_column($e['parts'],'damage'))===$e['damage']);
        verify($e['target']===1-$e['actor']);
        if ($m!=='attack') {
            verify(!isset($used[$m][$e['actor']]));
            $used[$m][$e['actor']] = true;
        }
        if ($m==='counter') verify($e['parent']===$j-1 && $r['events'][$j-1]['parry']);
        if ($m==='finale') verify(!$e['parry'] && !$e['crit'] && $e['rage'][$e['actor']]===0);
        if ($e['miss']) verify(!$e['damage'] && !$e['parry'] && !$e['crit']);
        $last = $e['startMs'];
        foreach ($e['parts'] as $part) {
            verify($part['ms']>$last && $part['damage']>=0);
            $last = $part['ms'];
        }
        $hp[$e['target']] -= $e['damage'];
        verify($hp===$e['hp'] && min($hp)>=0 && $last===$e['contactMs']);
    }
    verify($hp[$r['winner']]>$hp[1-$r['winner']]);
    if ($i<100) {
        $rolls = $r['rolls'];
        $repeat = BattleRules::fight($f,static function() use (&$rolls) { return array_shift($rolls); });
        verify($repeat===$r && !$rolls);
    }
}
verify(count($ends)===3 && count($actions)===6 && abs($wins-2500)<150);
echo "PASS 10000 battles, 100 exact replays, three endings, equal rivals: $wins/5000\n";
