<?php
return [
    'origin' => 'https://mingbai.lxi.be',
    'dsn' => 'mysql:host=localhost;dbname=DATABASE_NAME;charset=utf8mb4',
    'user' => 'DATABASE_USER',
    'password' => 'DATABASE_PASSWORD',
    'paw_arena_rewards' => true, // false stops new reservations, not pending awards
    'lottery_sales' => true, // false pauses new sales only
    // Optional absolute Node.js path. Omit to search runtime/node then PATH, or set false for local-only garages.
    // 'breaker_node' => '/usr/bin/node',
    'invitation_hash' => 'SHA256_OF_INVITATION',
];
