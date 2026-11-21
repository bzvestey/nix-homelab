{
  pkgs,
  bootstrapConfigurations,
  nixosConfigurations,
  preparedConfigurations,
}:
let
  inherit (pkgs) lib;
  quarantined =
    configuration:
    let
      c = configuration.config;
      units =
        map (name: "podman-${name}") (builtins.attrNames c.virtualisation.oci-containers.containers)
        ++ map (name: "tailscale-${name}") (builtins.attrNames c.fleet.tailscaleServiceProxy.proxies)
        ++ map (name: "tailscale-service-${name}") (builtins.attrNames c.fleet.tailscaleServices.services)
        ++ map (name: "postgres-${name}") (builtins.attrNames (c.fleet.localPostgres or { }));
    in
    !c.systemd.services.comin.enable
    && !c.systemd.services.caddy.enable
    && !c.systemd.services.cloudflared-fleet.enable
    && lib.all (name: !c.systemd.services.${name}.enable) units
    && lib.all (timer: !timer.enable) (
      builtins.attrValues (lib.filterAttrs (name: _: lib.hasPrefix "fleet-backup-" name) c.systemd.timers)
    )
    && c.fleet.storage.nfsMounts == { };
  c01 = nixosConfigurations.hl-node-01.config;
  c04 = nixosConfigurations.hl-node-04.config;
  c02 = preparedConfigurations.hl-node-02-remaining.config;
  c03 = preparedConfigurations.hl-node-03-staging.config;
in
assert lib.all quarantined (builtins.attrValues bootstrapConfigurations);
assert builtins.attrNames c04.fleet.tailscaleServices.services == [ "chaptarr" ];
assert
  builtins.attrNames c03.fleet.tailscaleServices.services == [
    "3dfarm"
    "audiobookshelf"
    "sure"
  ];
assert !(c04.fleet.preparedApplications.secretPaths ? tailscale-chaptarr-state-json);
assert !(c03.fleet.preparedApplications.secretPaths ? tailscale-audiobookshelf-state-json);
assert !(c04.fleet.backup.jobs ? tailscale-chaptarr-state);
assert !(c03.fleet.backup.jobs ? tailscale-audiobookshelf-state);
assert builtins.hasAttr "pocket-id" c01.virtualisation.oci-containers.containers;
assert builtins.hasAttr "mailrise" c01.virtualisation.oci-containers.containers;
assert !(builtins.hasAttr "pocket-id" c03.virtualisation.oci-containers.containers);
assert !(builtins.hasAttr "mailrise" c03.virtualisation.oci-containers.containers);
assert !(builtins.hasAttr "tailscale-mailrise-state" c03.fleet.backup.jobs);
assert !c03.fleet.cloudflared.enable;
assert !(builtins.hasAttr "homarr" c03.virtualisation.oci-containers.containers);
assert !(builtins.hasAttr "homarr-state" c03.fleet.backup.jobs);
assert !(builtins.hasAttr "tailscale-homarr-state-json" c03.fleet.preparedApplications.secretPaths);
assert c01.sops.secrets.mailrise-conf.uid == 999;
assert c01.sops.secrets.mailrise-conf.mode == "0400";
assert c01.fleet.tailscaleServiceProxy.proxies.mailrise.tcpForwards."25" == "127.0.0.1:8025";
assert
  c04.fleet.tailscaleServiceProxy.proxies.deluge-direct.tcpForwards."58846" == "127.0.0.1:58846";
assert c02.fleet.tailscaleServiceProxy.proxies.git-ssh.tcpForwards."22" == "127.0.0.1:2222";
assert c02.fleet.tailscaleServiceProxy.proxies.knot-ssh.tcpForwards."22" == "127.0.0.1:2223";
assert
  c02.fleet.tailscaleServiceProxy.proxies.immich
  == nixosConfigurations.hl-node-02.config.fleet.tailscaleServiceProxy.proxies.immich;
assert
  c02.virtualisation.oci-containers.containers.mealie
  == nixosConfigurations.hl-node-02.config.virtualisation.oci-containers.containers.mealie;
assert
  c01.fleet.preparedApplications.secretPaths.donetick-selfhosted-yaml
  == "/run/secrets/donetick-selfhosted.yaml";
assert
  c04.fleet.preparedApplications.secretPaths.publication-manager-master-key
  == "/run/secrets/publication-manager/master-key";
assert lib.all
  (
    c:
    lib.all (
      name: !lib.hasInfix "systemctl stop" c.fleet.backup.jobs."tailscale-${name}-state".createCommand
    ) (builtins.attrNames c.fleet.tailscaleServiceProxy.proxies)
  )
  [
    c01
    c02
    c03
    c04
  ];
pkgs.runCommand "remaining-batch-contract" { } "touch $out"
