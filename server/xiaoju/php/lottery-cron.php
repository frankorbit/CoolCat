<?php
declare(strict_types=1);
if (PHP_SAPI !== 'cli') exit;
require __DIR__.'/common.php';
require __DIR__.'/battle.php';
$config = require __DIR__.'/config.php';
$db = connect($config,__DIR__);
do {
    lockGroup(2);
    $now = microtime(true);
    battleTick($now);
    $count = lotteryTick($now);
    $db->commit();
} while ($count >= 50);
