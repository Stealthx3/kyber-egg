<?php
// Lab only (run by scripts/lab-pelican.sh inside the panel container):
// import egg-kyber.json from the synced working tree, add the allocation and create "KYBER lab".
// Usage: php /kyber-egg/scripts/lab-pelican.php <node-ip> <port>
require '/var/www/html/vendor/autoload.php';
$app = require '/var/www/html/bootstrap/app.php';
$app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();

use App\Enums\EggFormat;
use App\Models\Allocation;
use App\Models\Node;
use App\Models\Server;
use App\Models\User;
use App\Services\Allocations\AssignmentService;
use App\Services\Eggs\Sharing\EggImporterService;
use App\Services\Servers\ServerCreationService;

[$ip, $port] = [$argv[1], (int) $argv[2]];
$node = Node::query()->where('name', 'kyber-lab')->firstOrFail();

// Same UUID as before, so this updates the existing egg in place (as a panel import does).
$egg = app(EggImporterService::class)->fromContent(file_get_contents('/kyber-egg/egg-kyber.json'), EggFormat::JSON);
echo "egg: #{$egg->id} {$egg->name} (install container {$egg->script_container})\n";

$alloc = Allocation::query()->where('node_id', $node->id)->where('port', $port)->first();
if (!$alloc) {
    app(AssignmentService::class)->handle($node, ['allocation_ip' => $ip, 'allocation_ports' => [(string) $port]]);
    $alloc = Allocation::query()->where('node_id', $node->id)->where('port', $port)->firstOrFail();
}
echo "allocation: {$alloc->ip}:{$alloc->port}\n";

$server = Server::query()->where('name', 'KYBER lab')->first();
if (!$server) {
    // Placeholders for the required secrets: the owner replaces them in the Startup tab.
    $env = [];
    foreach ($egg->variables as $v) {
        $env[$v->env_variable] = $v->default_value ?? '';
    }
    $env['EA_EMAIL'] = 'set-in-startup-tab';
    $env['EA_PASSWORD'] = 'set-in-startup-tab';
    $env['KYBER_TOKEN'] = 'set-in-startup-tab';
    $env['KYBER_SERVER_NAME'] = 'KYBER lab';
    $server = app(ServerCreationService::class)->handle([
        'name' => 'KYBER lab',
        'owner_id' => User::query()->where('username', 'labadmin')->firstOrFail()->id,
        'egg_id' => $egg->id,
        'node_id' => $node->id,
        'allocation_id' => $alloc->id,
        'memory' => 0, 'swap' => 0, 'disk' => 0, 'io' => 500, 'cpu' => 0,
        'oom_killer' => false,
        'environment' => $env,
        'start_on_completion' => false,
    ]);
    echo "server: created #{$server->id} {$server->uuid} (install started)\n";
} else {
    echo "server: #{$server->id} {$server->uuid} exists\n";
}
