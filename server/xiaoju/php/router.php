<?php
// Local php -S router, intentionally excluded from the deployment.
if (PHP_SAPI !== 'cli-server') exit;
if (in_array(parse_url($_SERVER['REQUEST_URI'],PHP_URL_PATH), ['/static/style.css','/static/app.js'],true)) return false;
if (preg_match('~^/static/(?:pet|arena)-packs/v1/(?:index\.json|[0-9a-f]{64}\.ccpack)$~D', parse_url($_SERVER['REQUEST_URI'],PHP_URL_PATH))) return false;
require $_SERVER['DOCUMENT_ROOT'].'/index.php';
