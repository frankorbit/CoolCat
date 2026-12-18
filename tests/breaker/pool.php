<?php
declare(strict_types=1);
require_once __DIR__.'/../../server/xiaoju/php/breaker.php';

// Each combination of three spectators and both winning sides must conserve fish.
$count=0;
for ($a=1;$a<=5;$a++) for ($b=1;$b<=5;$b++) for ($c=1;$c<=5;$c++) {
    $bets=[
        ['uid'=>1,'side'=>0,'stake'=>$a],
        ['uid'=>2,'side'=>1,'stake'=>$b],
        ['uid'=>3,'side'=>0,'stake'=>$c],
    ];
    if (breakerPool($bets,0)!==null || breakerPool([$bets[0],$bets[2]],1)!==null)
        throw new RuntimeException('Expected refund');
    foreach ([-1,1] as $win) {
        $paid=breakerPool($bets,$win);
        if (array_sum($paid)!==$a+$b+$c) throw new RuntimeException('Fish total changed');
        foreach ($bets as $bet) {
            $amount=$paid[$bet['uid']]??0;
            $exact=($win===1-2*$bet['side'])?$bet['stake']*($a+$b+$c)/($win===1?$a+$c:$b):0;
            if (abs($amount-$exact)>=1) throw new RuntimeException('Invalid share');
        }
        $count++;
    }
}
echo "PASS: $count pools, draws and single-sided refunds\n";
