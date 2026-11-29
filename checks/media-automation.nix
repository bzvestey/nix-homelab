{ config, lib }:
let
  containers = config.virtualisation.oci-containers.containers;
  apps = [
    "deluge"
    "prowlarr"
    "radarr"
    "sonarr"
    "whisparr"
    "sabnzbd"
    "publication-manager"
  ];
  disruptive = [
    "deluge"
    "sabnzbd"
    "publication-manager"
  ];
  backupJob =
    name:
    config.fleet.backup.jobs.${if name == "whisparr" then "whisparr-v3-state" else "${name}-state"};
in
assert config.services.fleet.mediaAutomation.enable;
assert lib.all (name: builtins.hasAttr name containers) apps;
assert containers.deluge.ports == [ ];
assert builtins.elem "--network=container:gluetun" containers.deluge.extraOptions;
assert builtins.elem "--network=container:gluetun" containers.deluge-port-manager.extraOptions;
assert
  containers.gluetun.ports == [
    "127.0.0.1:8112:8112"
    "127.0.0.1:58846:58846"
  ];
assert !builtins.elem "--network=host" containers.gluetun.extraOptions;
assert containers.gluetun.environment.FIREWALL == "on";
# Trust only the host-side Podman gateway that forwards HTTPS into these apps.
assert lib.all
  (
    name:
    (containers.${name}.environment."${lib.toUpper name}__SERVER__TRUSTEDNETWORKS" or "")
    == "10.88.0.1/32"
  )
  [
    "prowlarr"
    "radarr"
    "sonarr"
  ];
assert lib.all (name: builtins.elem "/mnt/bulk/videos:/videos" containers.${name}.volumes) [
  "deluge"
  "radarr"
  "sonarr"
  "whisparr"
  "sabnzbd"
];
assert builtins.elem "/mnt/bulk/deluge-downloads:/downloads" containers.deluge.volumes;
assert containers.sabnzbd.ports == [ "127.0.0.1:8180:8080" ];
assert builtins.elem "--authfile=/run/secrets/publication-manager-registry.json"
  containers.publication-manager.extraOptions;
assert lib.all (
  name:
  let
    job = backupJob name;
  in
  job.frequency
  == (if builtins.elem name disruptive then "*-*-* 06:00:00 America/Los_Angeles" else "hourly")
  && job.backupClass == "database"
  && lib.all (path: lib.hasPrefix "/var/lib/media-automation/" path) job.paths
) apps;
assert builtins.elem "podman-gluetun.service" config.systemd.services.podman-deluge.bindsTo;
assert builtins.elem "podman-deluge-port-manager.service"
  config.fleet.backup.jobs.deluge-state.serviceUnits;
assert
  config.fleet.storage.nfsMounts.videos.source == "nas.tailbc181.ts.net:/mnt/spinners-1/videos";
assert
  config.fleet.storage.nfsMounts.deluge-downloads.source
  == "nas.tailbc181.ts.net:/mnt/spinners-1/kube-store/deluge/downloads";
assert
  config.fleet.storage.nfsMounts.publications.source
  == "nas.tailbc181.ts.net:/mnt/spinners-1/Computer";
assert lib.all
  (
    name:
    let
      unit = config.systemd.services."podman-${name}";
    in
    builtins.elem "mnt-bulk-videos.mount" unit.bindsTo
    && builtins.elem "/mnt/bulk/videos" unit.unitConfig.RequiresMountsFor
  )
  [
    "deluge"
    "radarr"
    "sonarr"
    "whisparr"
    "sabnzbd"
  ];
assert lib.all (
  name:
  let
    job = backupJob name;
  in
  job.owner == "1000"
  && job.group == "1000"
  && job.directoryMode == "0700"
  && containers.${name}.environmentFiles == [ "/run/secrets/${name}.env" ]
  && (lib.hasInfix "systemctl stop" job.createCommand == builtins.elem name disruptive)
) apps;
assert builtins.elem "/var/lib/media-automation/whisparr-v3:/config" containers.whisparr.volumes;
assert (backupJob "whisparr").paths == [ "/var/lib/media-automation/whisparr-v3" ];
assert config.fleet.backup.jobs.whisparr-state or null == null;
# The stopped-source Sonarr archive measured about 1.58 GiB at migration.
assert config.fleet.backup.jobs.sonarr-state.maxPayloadBytes >= 1698247656;
assert lib.all (name: lib.hasInfix "@sha256:" containers.${name}.image) (
  apps
  ++ [
    "gluetun"
    "deluge-port-manager"
  ]
);
assert lib.all (name: lib.all (port: lib.hasPrefix "127.0.0.1:" port) containers.${name}.ports) (
  apps ++ [ "gluetun" ]
);
assert
  lib.length (lib.unique (lib.concatMap (name: containers.${name}.ports) (apps ++ [ "gluetun" ])))
  == 8;
assert lib.assertMsg (containers ? chaptarr) "Media role must enable Chaptarr";
assert containers.chaptarr.ports == [ "127.0.0.1:8789:8789" ];
assert lib.hasInfix "@sha256:" containers.chaptarr.image;
assert containers.chaptarr.environment.PUID == "1000";
assert containers.chaptarr.environmentFiles == [ ];
assert !(config.fleet.localPostgres or { }) ? chaptarr;
assert lib.all (key: !(lib.hasInfix "Postgres" key)) (
  builtins.attrNames containers.chaptarr.environment
);
assert lib.all (volume: builtins.elem volume containers.chaptarr.volumes) [
  "/var/lib/media-automation/chaptarr:/config"
  "/mnt/bulk/book-library:/books"
  "/mnt/bulk/videos:/videos"
  "/mnt/bulk/deluge-downloads:/downloads"
];
assert
  config.fleet.storage.nfsMounts.book-library.source == "nas.tailbc181.ts.net:/mnt/spinners-1/books";
assert lib.all
  (mount: builtins.elem "podman-chaptarr" config.fleet.storage.nfsMounts.${mount}.dependentUnits)
  [
    "book-library"
    "videos"
    "deluge-downloads"
  ];
assert config.fleet.tailscaleServices.services.chaptarr.upstream == "http://127.0.0.1:8789";
assert !(config.fleet.tailscaleServiceProxy.proxies ? chaptarr);
assert config.fleet.backup.jobs.chaptarr-state.paths == [ "/var/lib/media-automation/chaptarr" ];
assert config.fleet.backup.jobs.chaptarr-state.interruptsService;
assert config.fleet.backup.jobs.chaptarr-state.frequency == "*-*-* 06:00:00 America/Los_Angeles";
true
