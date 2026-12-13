<?php
// Coolify v4.7.9/v4.7.10 upstream Server::sharesDevHostDocker() already selects the
// named-volume path translator (bootstrap/helpers/shared.php). Opt in only
// for this explicitly configured local management host; keep APP_ENV=production.
$path = '/var/www/html/app/Models/Server.php';
$source = file_get_contents($path);
$original = 'return isDev() && (string) $this->ip === self::DEV_TESTING_HOST_IP;';
$replacement = <<<'PHP'
return (isDev() && (string) $this->ip === self::DEV_TESTING_HOST_IP)
            || (getenv('NUXT_LAYERS_DESKTOP_SHARED_DAEMON') === '1' && (string) $this->ip === 'management-host');
PHP;
if ($source === false || substr_count($source, $original) !== 1) {
    throw new RuntimeException('Reviewed Coolify server translation hook differs; explicit review required.');
}
$helper = file_get_contents('/var/www/html/bootstrap/helpers/shared.php');
$config = file_get_contents('/var/www/html/config/constants.php');
if ($helper === false || !str_contains($helper, 'function devHostDockerPath(') || $config === false || !str_contains($config, 'DEV_COOLIFY_DATA_VOLUME') || !str_contains($config, 'DEV_COOLIFY_BACKUPS_VOLUME')) {
    throw new RuntimeException('Reviewed Coolify named-volume translation unavailable.');
}
if (file_put_contents($path, str_replace($original, $replacement, $source)) === false) {
    throw new RuntimeException('Cannot apply Desktop-only translation hook.');
}
