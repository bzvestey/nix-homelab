{
  config,
  lib,
  pkgs,
  ...
}:
let
  backups = import ../../../lib/application-backups.nix { inherit pkgs lib; };
  postgres = pkgs.postgresql_18;
  environmentFile = "/run/secrets/sure-env";
  health = "${pkgs.curl}/bin/curl --fail --max-time 10 --retry 90 --retry-all-errors --retry-delay 2 http://127.0.0.1:3040/up";
  units = [
    "podman-sure.service"
    "podman-sure-worker.service"
  ];
  container = {
    # Sure v0.7.6-hotfix.2, including Rails/Rack security fixes.
    image = "ghcr.io/we-promise/sure@sha256:08f4fb26cedd0e5743792178ee744c1ea8b3ccd8cd9da1941ffc3ba7ef16ae6c";
    environmentFiles = [ environmentFile ];
    environment = {
      SELF_HOSTED = "true";
      RAILS_ENV = "production";
      RAILS_ASSUME_SSL = "true";
      RAILS_FORCE_SSL = "false";
      APP_DOMAIN = "sure.tailbc181.ts.net";
      # Mailrise forwards messages to the owner's private notification destination.
      # SMTP travels over Tailscale; the listener does not use implicit TLS/auth.
      SMTP_ADDRESS = "mailrise.tailbc181.ts.net";
      SMTP_PORT = "25";
      SMTP_TLS_ENABLED = "false";
      EMAIL_SENDER = "sure@minastas.ninja";
      BINDING = "127.0.0.1";
      PORT = "3040";
      DB_HOST = "127.0.0.1";
      DB_PORT = "5435";
      POSTGRES_USER = "app";
      POSTGRES_DB = "app";
      REDIS_URL = "redis://127.0.0.1:6381/0";
      POSTHOG_FEEDBACK_ENABLED = "false";
      TZ = "America/Los_Angeles";
    };
    volumes = [ "/var/lib/sure:/rails/storage" ];
    # Match existing native loopback database connectivity; never bind Rails publicly.
    extraOptions = [ "--network=host" ];
  };
in
{
  imports = [ ../../fleet/local-postgres.nix ];
  options.services.fleet.sure.enable = lib.mkEnableOption "Sure personal finance";
  config = lib.mkIf config.services.fleet.sure.enable {
    sops.secrets.sure-env = {
      sopsFile = ../../../secrets/hosts/hl-node-03/sure.yaml;
      mode = "0400";
      restartUnits = [ "postgres-sure.service" ] ++ units;
    };
    systemd.tmpfiles.rules = [ "d /var/lib/sure 0700 1000 1000 -" ];
    services.redis.servers.sure = {
      enable = true;
      bind = "127.0.0.1";
      port = 6381;
      openFirewall = false;
      settings.appendonly = "yes";
    };
    virtualisation.oci-containers = {
      backend = "podman";
      containers = {
        sure = container;
        sure-worker = container // {
          cmd = [
            "bundle"
            "exec"
            "sidekiq"
          ];
        };
      };
    };
    systemd.services = {
      podman-sure = {
        requires = [
          "postgres-sure.service"
          "redis-sure.service"
        ];
        after = [
          "postgres-sure.service"
          "redis-sure.service"
        ];
        serviceConfig.ExecStartPost = health;
      };
      podman-sure-worker = {
        # Web's entrypoint migrates the database; wait for its HTTP readiness.
        requires = [
          "podman-sure.service"
          "redis-sure.service"
        ];
        after = [
          "podman-sure.service"
          "redis-sure.service"
        ];
      };
    };
    fleet = {
      preparedApplications.existingSecretPaths = [ environmentFile ];
      localPostgres.sure = {
        package = postgres;
        port = 5435;
        inherit environmentFile;
        initializeSQL = ''
          SELECT 'CREATE ROLE app LOGIN' WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'app') \gexec
          \getenv password POSTGRES_PASSWORD
          ALTER ROLE app PASSWORD :'password';
          SELECT 'CREATE DATABASE app OWNER app TEMPLATE template0' WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'app') \gexec
        '';
      };
      tailscaleServices.services.sure = {
        upstream = "http://127.0.0.1:3040";
        serviceUnit = "podman-sure.service";
      };
      backup.jobs = {
        sure-db =
          (backups.database {
            name = "sure";
            package = postgres;
            user = "postgres-sure";
            socket = "/run/postgres-sure";
            port = 5435;
            dataPath = "/var/lib/postgres-sure";
            healthCheckCommand = health;
          })
          // {
            serviceUnits = units;
          };
        sure-files =
          (backups.state {
            name = "sure";
            path = "/var/lib/sure";
            online = true;
            owner = "1000";
            group = "1000";
            healthCheckCommand = health;
          })
          // {
            serviceUnits = units;
            mode = "0600";
            directoryMode = "0700";
          };
      };
    };
  };
}
