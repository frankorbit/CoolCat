<?php
declare(strict_types=1);
ini_set('display_errors', '0');
header('Cache-Control: no-store');
header('X-Content-Type-Options: nosniff');
header('Referrer-Policy: no-referrer');
header('X-Frame-Options: DENY');
header("Content-Security-Policy: default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'");
header('Permissions-Policy: camera=(), microphone=(), geolocation=()');

$root = dirname(__DIR__) . '/xiaoju';
try {
    require $root . '/common.php';
    require $root . '/chat.php';
    require $root . '/cat.php';
    $config = require $root . '/config.php';
    $origin = $config['origin'];
    $secure = str_starts_with($origin, 'https://');
    if ($secure) {
        header('Strict-Transport-Security: max-age=31536000');
        if (($_SERVER['HTTPS'] ?? '') !== 'on' && ($_SERVER['SERVER_PORT'] ?? 0) != 443) {
            if ($_SERVER['REQUEST_METHOD'] !== 'GET') fail('请使用 HTTPS', 403);
            header("Location: $origin/", true, 302);
            exit;
        }
    }
    $path = explode('?', $_SERVER['REQUEST_URI'], 2)[0];
    $method = $_SERVER['REQUEST_METHOD'];
    if (in_array($method, ['GET', 'HEAD'], true) && in_array($path, ['/', '/index.php'], true)) {
        header('Content-Type: text/html; charset=utf-8');
        readfile($root . '/index.html');
        exit;
    }
    $body = requestBody($method, $path, $origin);
    $db = connect($config, $root);
    if ($path === '/healthz' && in_array($method, ['GET','HEAD'], true)) {
        respond(['ok'=>true]);
    }
    if (str_starts_with($path, '/api/cat/') && $method === 'POST') {
        relay(substr($path, 9), $body);
    }
    chat($method, $path, $body);
} catch (Throwable $e) {
    if (isset($db) && $db->inTransaction()) $db->rollBack();
    error_log('Xiaoju: '.get_class($e).' '.$e->getCode().' '.basename($e->getFile()).':'.$e->getLine());
    http_response_code(500);
    header('Content-Type: application/json');
    echo '{"error":"服务暂时遇到问题，请稍后重试"}';
}
