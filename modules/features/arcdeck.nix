{
  self,
  inputs,
  lib,
  ...
}:
{
  flake.nixosModules.arcdeck =
    {
      config,
      lib,
      ...
    }:
    let
      cfg = config.features.arcdeck;
    in
    {
      options.features.arcdeck.device = lib.mkOption {
        type = lib.types.str;
        default = "/dev/ttyACM0";
        description = ''
          Serial device of the LED matrix. A /dev/serial/by-id path survives
          replugging. Users get access to it from `hardware.inputmodule.enable`.
        '';
      };

      config = {
        home-manager.sharedModules = [ inputs.arcdeck.homeModules.default ];

        home-manager.users = self.lib.applyDesktopHome config (username: {
          services.arcdeck = {
            enable = true;
            inherit (cfg) device;
            # Turned on and put in the bar by ./noctalia/_settings.nix
            noctaliaPlugin = true;
          };
        });
      };
    };
}
