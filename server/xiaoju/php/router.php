<?php
// Local php -S router, intentionally excluded from the deployment.
if (PHP_SAPI !== 'cli-server') exit;
if (in_array(parse_url($_SERVER['REQUEST_URI'],PHP_URL_PATH), ['/static/style.css','/static/app.js'],true)) return false;
require $_SERVER['DOCUMENT_ROOT'].'/index.php';
