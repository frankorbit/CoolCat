<?php
declare(strict_types=1);
require_once __DIR__.'/../../server/xiaoju/php/BattleRules.php';
// Only deterministic fixtures. No production credentials, network or database.
$seed = 42;
$random = static function(int $lo,int $hi) use (&$seed): int {
    $seed = ($seed*48271)%2147483647;
    return intdiv($seed*($hi+1),2147483647);
};
$a = BattleRules::stats(50,100,1)+['name'=>'暹罗','breed'=>'新版暹罗猫','coat'=>'挖煤暹罗猫',
    'eye'=>'暹罗宝石蓝 (暹罗标配)','petID'=>'siamese-v2','accessory'=>'none','uid'=>1,'winXP'=>15,'loseXP'=>10];
$b = BattleRules::stats(50,100,0)+['name'=>'阿橘','breed'=>'橘猫','coat'=>'橘白猫',
    'eye'=>'柔和琥珀','petID'=>'','accessory'=>'none','uid'=>2,'winXP'=>15,'loseXP'=>10];
$out = [];
for ($n=0;$n<20000 && count($out)<4;$n++) {
    $report = BattleRules::fight([$a,$b],$random);
    unset($report['rolls']);
    $moves = [];
    foreach ($report['events'] as $e) {
        if ($e['miss'] && $e['target']===0) $moves['dodge']=1;
        elseif (!$e['miss'] && $e['actor']===0 && $e['actionId']!=='attack') $moves[$e['actionId']]=1;
    }
    $key = count($moves)===5 && isset($moves['finale']) ? 'skills' : $report['endReason'];
    $out[$key] ??= ['id'=>str_repeat('0',32),'rulesVersion'=>2,'phase'=>'done','odds'=>5000,'fighters'=>[$a,$b],
        'playAt'=>100,'deadline'=>98.5,'stake'=>0,'payout'=>0,'report'=>$report,'awards'=>array_map(
            fn($i)=>['power'=>50,'xp'=>$report['winner']===$i ? 15 : 10,'stamina'=>$report['winner']===$i ? 80 : 70],[0,1])];
}
echo json_encode($out,JSON_THROW_ON_ERROR|JSON_UNESCAPED_UNICODE);
