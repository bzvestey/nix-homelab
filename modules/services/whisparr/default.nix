{
  config,
  lib,
  pkgs,
  ...
}:
let
  backups = import ../../../lib/application-backups.nix { inherit pkgs lib; };
  # Eros cannot reuse the v2 database; leave the old directory intact for rollback.
  stateDir = "/var/lib/media-automation/whisparr-v3";
in
{
  options.services.fleet.whisparr.enable = lib.mkEnableOption "Whisparr";
  config = lib.mkIf config.services.fleet.whisparr.enable {
    virtualisation.oci-containers = {
      backend = "podman";
      containers.whisparr = {
        image = "ghcr.io/hotio/whisparr@sha256:155c22dba13552c02bc3b4843e8d70b0b999b987686b657b25e7fae4e05a5dae";
        environmentFiles = [ "/run/secrets/whisparr.env" ];
        environment = {
          PUID = "1000";
          PGID = "1000";
          TZ = "America/Los_Angeles";
        };
        volumes = [
          "${stateDir}:/config"
          "/mnt/bulk/videos:/videos"
        ];
        ports = [ "127.0.0.1:6969:6969" ];
      };
    };
    systemd.tmpfiles.rules = [ "d ${stateDir} 0700 1000 1000 -" ];
    systemd.services.podman-whisparr.unitConfig.ConditionPathIsReadable = "/run/secrets/whisparr.env";
    fleet = {
      storage.nfsMounts.videos = {
        source = "nas.tailbc181.ts.net:/mnt/spinners-1/videos";
        target = "/mnt/bulk/videos";
        dependentUnits = [ "podman-whisparr" ];
      };
      ingress.routes = [
        {
          hostname = "whisparr.tailbc181.ts.net";
          upstream = "http://127.0.0.1:6969";
          exposure = "tailnet";
        }
      ];
      backup.jobs.whisparr-v3-state =
        (backups.state {
          name = "whisparr-v3";
          path = stateDir;
          sqliteDatabases = [
            "whisparr3.db"
            "logs.db"
          ];
          exclude = [
            "/Backups/"
            "/logs/"
          ];
          owner = "1000";
          group = "1000";
          healthCheckCommand = "${pkgs.curl}/bin/curl --fail --max-time 10 --retry 60 --retry-all-errors --retry-delay 1 http://127.0.0.1:6969/";
        })
        // {
          frequency = "hourly";
          backupClass = "database";
          mode = "0600";
          directoryMode = "0700";
        };
    };
  };
}
