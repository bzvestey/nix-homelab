{
  config,
  lib,
  pkgs,
  ...
}:
let
  backups = import ../../../lib/application-backups.nix { inherit pkgs lib; };
in
{
  options.services.fleet.print-farm-manager.enable = lib.mkEnableOption "Print Farm Manager";
  config = lib.mkIf config.services.fleet.print-farm-manager.enable {
    virtualisation.oci-containers = {
      backend = "podman";
      containers.print-farm-manager = {
        # Published latest image inspected 2026-11-21; no version tags are published.
        image = "ghcr.io/joeltelling/print-farm-manager@sha256:041d35ce4a74c2cac1ac6ce7bb19caeafc7ce1dc51dba27ec5f83fd29fea5e71";
        ports = [ "127.0.0.1:3030:3000" ];
        environment.TZ = "America/Los_Angeles";
        volumes = [
          "/var/lib/print-farm-manager/data:/app/server/data"
          "/var/lib/print-farm-manager/gcode:/app/server/gcode"
        ];
      };
    };
    systemd.tmpfiles.rules = [
      "d /var/lib/print-farm-manager 0700 root root -"
      "d /var/lib/print-farm-manager/data 0700 root root -"
      "d /var/lib/print-farm-manager/gcode 0700 root root -"
    ];
    fleet = {
      # No application authentication: tailnet grants must restrict operators.
      tailscaleServices.services."3dfarm" = {
        upstream = "http://127.0.0.1:3030";
        serviceUnit = "podman-print-farm-manager.service";
      };
      backup.jobs.print-farm-manager-state =
        (backups.state {
          name = "print-farm-manager";
          path = "/var/lib/print-farm-manager";
          sqliteDatabases = [ "data/farm.db" ];
          healthCheckCommand = "${pkgs.curl}/bin/curl --fail --max-time 10 --retry 60 --retry-all-errors --retry-delay 1 http://127.0.0.1:3030/";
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
