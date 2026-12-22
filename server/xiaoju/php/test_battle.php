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

$checks = 0;
foreach (BattleRules::STYLES as $i=>$_) foreach (BattleRules::STYLES as $j=>$unused) {
    $evenA = BattleRules::stats(50,15,$i);
    $evenB = BattleRules::stats(50,100,$j);
    $edge = BattleRules::odds([$evenA,$evenB])-5000;
    verify(($edge<=>0)===[0,1,0,-1][($j-$i+4)%4]);
    $seed = 12345;
    $r = BattleRules::fight([$evenA,$evenB],$random);
    $seed = 12345;
    verify($r===BattleRules::fight([BattleRules::stats(50,100,$i),BattleRules::stats(50,15,$j)],$random));
    for ($other=1;$other<=100;$other++) {
        $b = BattleRules::stats($other,100,$j);
        $last = 0;
        for ($power=1;$power<=100;$power++) {
            $a = BattleRules::stats($power,15,$i);
            $v = BattleRules::odds([$a,$b]);
            verify($v>500 && $v<9500 && $v>=$last && $v+BattleRules::odds([$b,$a])===10000);
            verify($v===BattleRules::odds([BattleRules::stats($power,100,$i),$b]));
            $last = $v;
            $checks++;
        }
    }
}
$upsets = 0;
$weak = BattleRules::stats(1,15,1);
$strong = BattleRules::stats(100,100,0);
for ($i=0;$i<20000;$i++) $upsets += 1-BattleRules::fight([$weak,$strong],$random,false)['winner'];
verify($upsets>1000 && abs($upsets/2-BattleRules::odds([$weak,$strong]))<250);
echo "PASS $checks odds: monotonic, complementary, stamina independent. Upsets: $upsets/20000\n";

foreach ([[0,0,0],[1,0,0],[2,0,12],[4,0,12],[5,0,24],[0,1,12],[1,1,12],[2,1,24],[0,2,24],[100,100,24]] as [$hits,$letters,$cost])
    verify(BattleRules::conductPenalty($hits,$letters)===$cost);
$rates = [];
foreach ([0,12,24] as $deduction) {
    $a = $even + ['conductPenalty'=>$deduction];
    $quote = BattleRules::odds([$a,$even]);
    $seed = 207;
    $wins = 0;
    for ($i=0;$i<30000;$i++) $wins += 1-BattleRules::fight([$a,$even],$random,false)['winner'];
    verify(abs($wins/3-$quote)<200);
    verify(BattleRules::odds([$a,$a])===5000);
    verify($quote+BattleRules::odds([$even,$a])===10000);
    $rates[] = $wins;
    printf("penalty %d, estimate %.2f%%, fights %.2f%%\n",$deduction,$quote/100,$wins/300);
}
verify($rates[0]>$rates[1] && $rates[1]>$rates[2]);
$last = 0;
foreach (range(-131,131) as $diff) {
    $v = BattleRules::odds([BattleRules::stats(131+$diff,100,0),BattleRules::stats(131,100,0)]);
    verify($v>=$last && $v>500 && $v<9500);
    $last = $v;
}

// Exhaust all matchups when checking the public quote, then exercise the
// actual independent draws. Broad bounds avoid a flaky exact frequency test.
$last=0;
for ($d=-123; $d<=123; ++$d) {
    $a=BattleRules::stats(124+$d,15,3);
    $b=BattleRules::stats(124,100,1);
    $q=BattleRules::publicOdds($a,$b);
    verify($q>=$last && $q+BattleRules::publicOdds($b,$a)===10000);
    $last=$q;
    $sum=0;
    for ($i=0;$i<4;++$i) for ($j=0;$j<4;++$j) {
        $a['style']=$i; $b['style']=$j;
        verify(BattleRules::publicOdds($a,$b)===$q);
        $sum+=BattleRules::odds([$a,$b]);
    }
    verify(abs($q-$sum/16)<=0.5);
}
$counts=array_fill(0,16,0);
$wins=0;
for ($i=0;$i<40000;++$i) {
    [$a,$b]=BattleRules::drawStyles([BattleRules::stats(40,15,3),BattleRules::stats(40,100,0)]);
    ++$counts[4*$a['style']+$b['style']];
    $wins+=1-BattleRules::fight([$a,$b],null,false)['winner'];
}
verify(min($counts)>2100 && max($counts)<2900 && abs($wins-20000)<600);
echo "Independent random styles / 40000: ".json_encode($counts).", left wins $wins\n";
