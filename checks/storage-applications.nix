{ host, lib }:
let
  c = host.config;
  containers = c.virtualisation.oci-containers.containers;
  jobs = c.fleet.backup.jobs;
in
assert lib.assertMsg (builtins.all (name: builtins.hasAttr name containers) [
  "jellyfin"
  "kavita"
  "vikunja"
]) "storage role must enable all three applications";
assert containers.jellyfin.ports == [ "127.0.0.1:8096:8096" ];
assert containers.kavita.ports == [ "127.0.0.1:5000:5000" ];
assert containers.vikunja.environment.VIKUNJA_SERVICE_INTERFACE == "127.0.0.1:3456";
assert containers.vikunja.environment.VIKUNJA_DATABASE_HOST == "127.0.0.1:5434";
assert builtins.elem "/mnt/bulk/videos:/data:ro" containers.jellyfin.volumes;
assert builtins.elem "/mnt/bulk/books:/data/books:ro" containers.kavita.volumes;
assert builtins.elem "/mnt/bulk/syncthing:/data/syncthing:ro" containers.kavita.volumes;
assert builtins.all
  (
    name:
    builtins.elem "--device=/dev/dri:/dev/dri" containers.${name}.extraOptions
    && containers.${name}.environment.PUID == "1000"
    && lib.hasInfix ".fleet-restored" c.systemd.services."podman-${name}".serviceConfig.ExecCondition
  )
  [
    "jellyfin"
    "kavita"
  ];
assert builtins.all (mount: mount.automountConfig.TimeoutIdleSec == "0") c.systemd.automounts;
assert jobs.vikunja-db.paths == [ "/var/lib/postgres-vikunja" ];
assert jobs.jellyfin-state.paths == [ "/var/lib/jellyfin" ];
assert jobs.kavita-state.paths == [ "/var/lib/kavita" ];
assert jobs.vikunja-files.paths == [ "/var/lib/vikunja" ];
assert lib.versions.major c.fleet.localPostgres.vikunja.package.version == "18";
assert builtins.all
  (name: jobs.${name}.frequency == "hourly" && jobs.${name}.backupClass == "database")
  [
    "jellyfin-state"
    "kavita-state"
    "vikunja-db"
  ];
assert builtins.all (name: !lib.hasInfix "systemctl stop" jobs.${name}.createCommand) [
  "jellyfin-state"
  "vikunja-files"
];
assert builtins.all (
  mount: lib.hasPrefix "nas.tailbc181.ts.net:" mount.source && mount.dependentUnits != [ ]
) (lib.attrValues c.fleet.storage.nfsMounts);
assert builtins.all
  (
    name:
    lib.hasPrefix "/run/secrets/" c.systemd.services."podman-${name}".unitConfig.ConditionPathExists
  )
  [
    "jellyfin"
    "kavita"
    "vikunja"
  ];
assert lib.assertMsg (containers ? audiobookshelf) "Storage role must enable Audiobookshelf";
assert containers.audiobookshelf.ports == [ "127.0.0.1:13378:13378" ];
assert containers.audiobookshelf.user == "1000:1000";
assert containers.audiobookshelf.environment.PORT == "13378";
assert containers.audiobookshelf.environmentFiles == [ ];
assert lib.hasInfix "@sha256:" containers.audiobookshelf.image;
assert lib.all (volume: builtins.elem volume containers.audiobookshelf.volumes) [
  "/var/lib/audiobookshelf/config:/config"
  "/var/lib/audiobookshelf/metadata:/metadata"
  "/mnt/bulk/book-library:/books:rw"
];
assert
  c.fleet.storage.nfsMounts.books.source == "nas.tailbc181.ts.net:/mnt/spinners-1/Computer/books";
assert
  c.fleet.storage.nfsMounts.book-library.source == "nas.tailbc181.ts.net:/mnt/spinners-1/books";
assert builtins.elem "podman-audiobookshelf" c.fleet.storage.nfsMounts.book-library.dependentUnits;
assert c.fleet.tailscaleServices.services.audiobookshelf.upstream == "http://127.0.0.1:13378";
assert !(c.fleet.tailscaleServiceProxy.proxies ? audiobookshelf);
assert jobs.audiobookshelf-state.paths == [ "/var/lib/audiobookshelf" ];
assert jobs.audiobookshelf-state.interruptsService;
assert jobs.audiobookshelf-state.frequency == "*-*-* 06:00:00 America/Los_Angeles";
assert lib.assertMsg (
  containers ? print-farm-manager
) "Storage role must enable Print Farm Manager";
assert containers.print-farm-manager.ports == [ "127.0.0.1:3030:3000" ];
assert lib.hasInfix "@sha256:" containers.print-farm-manager.image;
assert
  containers.print-farm-manager.volumes == [
    "/var/lib/print-farm-manager/data:/app/server/data"
    "/var/lib/print-farm-manager/gcode:/app/server/gcode"
  ];
assert c.fleet.tailscaleServices.services."3dfarm".upstream == "http://127.0.0.1:3030";
assert
  c.fleet.tailscaleServices.services."3dfarm".serviceUnit == "podman-print-farm-manager.service";
assert !(c.fleet.tailscaleServiceProxy.proxies ? "3dfarm");
assert lib.all (route: route.hostname != "3dfarm.tailbc181.ts.net") c.fleet.ingress.routes;
assert jobs.print-farm-manager-state.paths == [ "/var/lib/print-farm-manager" ];
assert jobs.print-farm-manager-state.requiredPaths == [ "state/data/farm.db" ];
assert !jobs.print-farm-manager-state.interruptsService;
assert jobs.print-farm-manager-state.frequency == "hourly";
assert lib.assertMsg (
  containers ? sure && containers ? sure-worker
) "Sure web and sync worker must be enabled";
assert containers.sure.environment.BINDING == "127.0.0.1";
assert containers.sure.environment.PORT == "3040";
assert containers.sure.environment.RAILS_ASSUME_SSL == "true";
assert containers.sure.environment.POSTHOG_FEEDBACK_ENABLED == "false";
assert lib.all
  (
    name:
    containers.${name}.environment.SMTP_ADDRESS == "mailrise.tailbc181.ts.net"
    && containers.${name}.environment.SMTP_PORT == "25"
    && containers.${name}.environment.SMTP_TLS_ENABLED == "false"
    && containers.${name}.environment.EMAIL_SENDER == "sure@minastas.ninja"
  )
  [
    "sure"
    "sure-worker"
  ];
assert containers.sure.environmentFiles == [ "/run/secrets/sure-env" ];
assert containers.sure.image == containers.sure-worker.image;
assert lib.hasInfix "@sha256:" containers.sure.image;
assert c.fleet.tailscaleServices.services.sure.upstream == "http://127.0.0.1:3040";
assert lib.all (route: route.hostname != "sure.tailbc181.ts.net") c.fleet.ingress.routes;
assert c.services.redis.servers.sure.bind == "127.0.0.1";
assert !c.services.redis.servers.sure.openFirewall;
assert lib.assertMsg (
  lib.versions.major c.fleet.localPostgres.sure.package.version == "18"
) "Sure must run PostgreSQL 18";
assert jobs.sure-db.paths == [ "/var/lib/postgres-sure" ];
assert builtins.elem "podman-sure-worker.service" jobs.sure-db.serviceUnits;
assert builtins.elem "podman-sure-worker.service" jobs.sure-files.serviceUnits;
assert c.sops.secrets.sure-env.mode == "0400";
true
