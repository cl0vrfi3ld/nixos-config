{
  self,
  inputs,
  lib,
  ...
}:
{
  flake.nixosModules.bitwarden =
    {
      config,
      pkgs,
      lib,
      ...
    }:
    {
      config = {
        environment.systemPackages = [
          pkgs.bitwarden-desktop
        ];

        # Bitwarden keeps its vault key in memfd_secret memory by default, and the
        # kernel disables hibernation while any process holds some. mlock avoids
        # that, but lets the key reach the hibernation image (swap is on LUKS).
        # https://github.com/bitwarden/clients/issues/21661
        environment.sessionVariables.SECURE_KEY_CONTAINER_BACKEND = "mlock";

        # the current version of `bitwarden-desktop` on the `nixos-unstable` uses
        # an EOL version of electron. this is a temporary override until an
        # updated package gets processed through hydra
        nixpkgs.config.permittedInsecurePackages = [
          "electron-39.8.10"
        ];
      };
    };
}
