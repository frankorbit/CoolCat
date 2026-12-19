<?php
declare(strict_types=1);
require_once __DIR__.'/../../server/xiaoju/php/BattleRules.php';
// Deterministic, no network, wallet or database.
$seed = 42;
$random = static function(int $lo, int $hi) use (&$seed): int {
    $seed = ($seed*48271)%2147483647;
    return $lo+intdiv($seed*($hi-$lo+1),2147483647);
};
$a = BattleRules::stats(50,100,0)+['name'=>'小黑','breed'=>'罗小黑','coat'=>'黑猫',
    'eye'=>'柔和琥珀','petID'=>'xiaohei-vector','accessory'=>'none','uid'=>1,'winXP'=>15,'loseXP'=>10];
$b = BattleRules::stats(50,100,1)+['name'=>'暹罗','breed'=>'新版暹罗猫','coat'=>'挖煤暹罗猫',
    'eye'=>'暹罗宝石蓝 (暹罗标配)','petID'=>'siamese-v2','accessory'=>'none','uid'=>2,'winXP'=>15,'loseXP'=>10];
$out = [];
for ($n=0;$n<50000;$n++) {
    $report = BattleRules::fight([$a,$b],$random);
    unset($report['rolls']);
    $moves = [];
    foreach ($report['events'] as $e) {
        if ($e['miss']) $moves[$e['target'].'dodge']=1;
        elseif ($e['actionId']!=='attack') $moves[$e['actor'].$e['actionId']]=1;
    }
    $ticket = ['id'=>str_repeat('0',32),'rulesVersion'=>2,'phase'=>'done','odds'=>5000,'fighters'=>[$a,$b],
        'playAt'=>100,'deadline'=>98.5,'stake'=>0,'payout'=>0,'report'=>$report,'awards'=>array_map(
            fn($i)=>['power'=>50,'xp'=>$report['winner']===$i ? 15 : 10,'stamina'=>$report['winner']===$i ? 80 : 70],[0,1])];
    $out[$report['endReason']] ??= $ticket;
    if (count($moves)>($best??0) && !isset($moves['0decider']) && !isset($moves['1decider'])) {
        $out['showcase']=$ticket;
        $best=count($moves);
    }
    foreach ([0,1] as $i) {
        if (count(array_intersect_key($moves,array_flip(array_map(fn($m)=>$i.$m,['claws','moon','counter','dodge','finale']))))===5)
            $out["side$i"] ??= $ticket;
    }
    if ($best==10 && count($out)>=6) break;
}
foreach ($out as $name => $ticket) {
    file_put_contents($argv[1]."/$name.json",json_encode($ticket,JSON_THROW_ON_ERROR|JSON_UNESCAPED_UNICODE));
}
