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
  options.services.fleet.audiobookshelf.enable = lib.mkEnableOption "Audiobookshelf";
  config = lib.mkIf config.services.fleet.audiobookshelf.enable {
    virtualisation.oci-containers = {
      backend = "podman";
      containers.audiobookshelf = {
        image = "ghcr.io/advplyr/audiobookshelf@sha256:60064c23f32fd9099fd39e82c5132c51701d1221135bbca04cd099b589e1edc3";
        user = "1000:1000";
        environment = {
          # Non-root processes need an unprivileged container port.
          PORT = "13378";
          TZ = "America/Los_Angeles";
        };
        ports = [ "127.0.0.1:13378:13378" ];
        volumes = [
          "/var/lib/audiobookshelf/config:/config"
          "/var/lib/audiobookshelf/metadata:/metadata"
          "/mnt/bulk/book-library:/books:rw"
        ];
      };
    };
    systemd.tmpfiles.rules = [
      "d /var/lib/audiobookshelf 0700 1000 1000 -"
      "d /var/lib/audiobookshelf/config 0700 1000 1000 -"
      "d /var/lib/audiobookshelf/metadata 0700 1000 1000 -"
    ];
    fleet = {
      tailscaleServices.services.audiobookshelf = {
        upstream = "http://127.0.0.1:13378";
        serviceUnit = "podman-audiobookshelf.service";
      };
      storage.nfsMounts.book-library = {
        source = "nas.tailbc181.ts.net:/mnt/spinners-1/books";
        target = "/mnt/bulk/book-library";
        dependentUnits = [ "podman-audiobookshelf" ];
      };
      backup.jobs.audiobookshelf-state =
        (backups.state {
          name = "audiobookshelf";
          path = "/var/lib/audiobookshelf";
          owner = "1000";
          group = "1000";
          restorePreservePaths = [ "metadata/tmp" ];
          online = false;
          sqliteDatabases = [ "config/absdatabase.sqlite" ];
          healthCheckCommand = "${pkgs.curl}/bin/curl --fail --max-time 10 --retry 60 --retry-all-errors --retry-delay 1 http://127.0.0.1:13378/ping";
        })
        // {
          backupClass = "database";
          mode = "0600";
          directoryMode = "0700";
          # Initial state is below 1 MiB; metadata and cover images will grow.
          maxPayloadBytes = 4294967296;
        };
    };
  };
}
