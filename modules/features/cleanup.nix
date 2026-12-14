{
  self,
  inputs,
  lib,
  ...
}:
{
  # User-level housekeeping. Nix store cleanup lives in nh.nix.
  flake.nixosModules.cleanup =
    { config, pkgs, ... }:
    {
      home-manager.users = self.lib.applyDesktopHome config (_: {
        # Purge items that have sat in the trash for more than 30 days. trash-empty
        # covers every trash dir it finds, including /too/.Trash-<uid>.
        systemd.user.services.trash-empty = {
          Unit.Description = "Empty trash items older than 30 days";
          Service = {
            Type = "oneshot";
            ExecStart = "${lib.getExe' pkgs.trash-cli "trash-empty"} -f 30";
          };
        };

        systemd.user.timers.trash-empty = {
          Unit.Description = "Empty old trash items daily";
          Timer = {
            OnCalendar = "daily";
            Persistent = true;
            RandomizedDelaySec = "1h";
          };
          Install.WantedBy = [ "timers.target" ];
        };
      });
    };
}
