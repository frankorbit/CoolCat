<?php
declare(strict_types=1);

/** All probabilities are integer percentages. Attack and defence use units of 1/200. */
final class BattleRules {
    const VERSION = 2; // wire format (including replays)
    const ODDS_VERSION = 4;
    // Each style beats the next one. No stat bonuses stack with the matchup.
    const STYLES = ['均衡','迅捷','强攻','坚韧'];
    const EDGE = 8;
    static function conductPenalty(int $punches,int $abusive): int {
        $tier = $punches>=5 ? 2 : (int)($punches>=2);
        return 12*min(2,$tier+$abusive);
    }
    const MOVES = ['attack','claws','moon','finale','counter','decider'];
    const BOND = [ // points, daily cap, minimum interval in seconds
        'visit'=>[5,5,0], 'pet'=>[3,30,1], 'catchToy'=>[1,20,1], 'feed'=>[5,30,0],
        'music'=>[1,12,290], 'claude'=>[1,10,1], 'gift'=>[3,3,0], 'focus'=>[3,12,55],
    ];

    static function threshold(int $power): int {
        return $power < 30 ? 50 : ($power < 60 ? 100 : 150);
    }

    static function gain(array &$p, int $points): int {
        if ($p['power'] >= 100) return 0;
        $p['xp'] += $points;
        while ($p['power'] < 100 && $p['xp'] >= ($need = self::threshold($p['power']))) {
            $p['xp'] -= $need;
            $p['power']++;
        }
        if ($p['power'] === 100) {
            $points -= $p['xp'];
            $p['xp'] = 0;
        }
        return $points;
    }

    static function stats(int $power, int $stamina, int $style): array {
        $atk200 = $def200 = (20+$power)*200;
        [$speed,$crit,$evade] = [50,12,10];
        return compact('power','stamina','style','atk200','def200','speed','crit','evade');
    }

    // Only the ranked strength difference changes. Permanent power, level,
    // XP thresholds and the admission cost never see this adjustment.
    static function publicGap(array $a,array $b): int {
        return ($a['power']-($a['conductPenalty'] ?? 0))-($b['power']-($b['conductPenalty'] ?? 0));
    }

    private static function gap(array $a,array $b): int {
        $edge = match (($b['style']-$a['style']+4)%4) {
            1 => self::EDGE, 3 => -self::EDGE, default => 0
        };
        return self::publicGap($a,$b)+$edge;
    }

    private static function factor(int $gap): int {
        // Diminishing returns without a hard cutoff. Even at +131 the
        // multiplier is only 1.199, leaving misses, crits and counters relevant.
        return 400000 + intdiv(140000*$gap,100+abs($gap));
    }

    /** Inject a bounded integer source only in tests and independent odds estimation. */
    static function fight(array $fighters, ?callable $random=null, bool $record=true): array {
        [$a,$b] = $fighters;
        $random ??= 'random_int';
        $first = max(30,min(70,50+$a['speed']-$b['speed']));
        $gap = self::gap($a,$b);
        $factor = [self::factor($gap),self::factor(-$gap)];
        $hp = [100,100];
        $rage = $used = [0,0];
        $events = $rolls = [];
        $roll = static function(int $n=100) use ($random,$record,&$rolls): int {
            $v = $random(0,$n-1);
            if ($record) $rolls[] = $v;
            return $v;
        };
        $time = 4400;
        $hit = static function(int $round,int $actor,int $m,int $amount,bool $miss=false,
                               bool $crit=false,bool $parry=false) use (&$hp,&$rage,&$time,&$events,$record) {
            $target = 1-$actor;
            $damage = min($amount,$hp[$target]);
            $hp[$target] -= $damage;
            if (!$record) return;
            $seq = count($events);
            $parent = $m===4 ? $seq-1 : null;
            $actionId = self::MOVES[$m];
            $startMs = $time;
            $contactMs = $time + [350,470,490,610,235,350][$m];
            $time = $contactMs + ($parry ? 90 : 300);
            $parts = [];
            $n = $m===1 && !$miss ? min(3,$damage) : 1;
            for ($j=1; $j<=$n; $j++) {
                $parts[] = ['ms'=>$contactMs-($n-$j)*90,
                    'damage'=>intdiv($damage*$j,$n)-intdiv($damage*($j-1),$n)];
            }
            $events[] = compact('seq','round','actor','target','actionId','parent','startMs',
                'contactMs','miss','crit','parry','damage','hp','rage','parts');
        };
        for ($r=1; $r<=5 && min($hp)>0; $r++) {
            $i = $roll()<$first ? 0 : 1;
            for ($j=0; $j<2 && min($hp)>0; $j++, $i=1-$i) {
                $o = 1-$i;
                if ($rage[$i]>=100 && !($used[$i]&8)) {
                    $m = 3;
                    $rage[$i] = 0;
                } else {
                    $q = $roll();
                    $m = $q<30 ? 1 : ($q<60 ? 2 : 0);
                    if ($used[$i] & (1<<$m)) $m = 0;
                }
                $used[$i] |= 1<<$m;
                $miss = $roll()<$fighters[$o]['evade'];
                $crit = !$miss && $m!==3 && $roll()<$fighters[$i]['crit'];
                $parry = !$miss && $m!==3 && !($used[$o]&16) && $roll()<20;
                $raw = $miss ? 0 : 18*$factor[$i]*[100,135,140,180][$m]*(85+$roll(31))
                                     *($crit ? 150 : 100)*($parry ? 70 : 100);
                if (!($used[$i]&8)) $rage[$i] = min(100,$rage[$i]+20);
                if (!$miss && !($used[$o]&8)) $rage[$o] = min(100,$rage[$o]+10);
                if ($parry) $used[$o] |= 16;
                $hit($r,$i,$m,intdiv($raw+20000000000000,40000000000000),$miss,$crit,$parry);
                if ($parry && $hp[$o]>0) {
                    $hit($r,$o,4,intdiv(18*45*$factor[$o]+20000000,40000000));
                }
            }
        }
        $endReason = min($hp)===0 ? 'ko' : 'points';
        if ($hp[0]===$hp[1]) {
            $endReason = 'decider';
            $hit(6,$roll()<$first ? 0 : 1,5,1);
        }
        $winner = $hp[0]>$hp[1] ? 0 : 1;
        return compact('winner','endReason','events','rolls');
    }

    static function drawStyles(array $fighters): array {
        foreach ([0,1] as $side) {
            $fighters[$side]['style'] = random_int(0,count(self::STYLES)-1);
        }
        return $fighters;
    }

    // Four of the sixteen pairs favour each side, eight are neutral.
    // Round only on the stronger side to preserve complementary payouts.
    static function publicOdds(array $a,array $b): int {
        $gap = self::publicGap($a,$b);
        if (!$gap) return 5000;
        if ($gap<0) return 10000-self::publicOdds($b,$a);
        $a['style'] = 0;
        $sum = 0;
        foreach (array_keys(self::STYLES) as $style) {
            $b['style'] = $style;
            $sum += self::odds([$a,$b]);
        }
        return (int)round($sum/count(self::STYLES));
    }

    static function odds(array $fighters): int {
        $gap = self::gap(...$fighters);
        if (!$gap) return 5000;
        static $cache = [];
        $d = abs($gap);
        if (!isset($cache[$d])) {
            // Paired sides, independent fixed stream per trial. At higher power
            // the same hits deal >= damage and incoming hits deal <= damage.
            // KO can only shorten this trial, never shift the next one's rolls.
            $a = self::stats($d,100,0);
            $b = self::stats(0,100,0);
            $seed = 0;
            $rng = static function($lo,$hi) use (&$seed) {
                $seed = ($seed*48271)%2147483647;
                return intdiv($seed*($hi+1),2147483647);
            };
            $wins = 0;
            $pairs = 2048;
            for ($i=1;$i<=$pairs;$i++) {
                $seed = $i*104729;
                $wins += 1-self::fight([$a,$b],$rng,false)['winner'];
                $seed = $i*104729;
                $wins += self::fight([$b,$a],$rng,false)['winner'];
            }
            $cache[$d] = min(9900,(int)round(10000*$wins/(2*$pairs)));
        }
        return $gap<0 ? 10000-$cache[$d] : $cache[$d];
    }
}
