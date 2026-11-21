{ config, lib, ... }:
{
  imports = [
    ./storage-shared.nix
    ./audiobookshelf
    ./jellyfin
    ./kavita
    ./print-farm-manager
    ./vikunja
  ];
  config = lib.mkIf config.services.fleet.storageApplications.enable {
    services.fleet =
      lib.genAttrs [ "audiobookshelf" "jellyfin" "kavita" "print-farm-manager" "vikunja" ]
        (_: {
          enable = lib.mkDefault true;
        });
  };
}
