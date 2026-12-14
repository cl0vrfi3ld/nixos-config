{
  self,
  inputs,
  lib,
  ...
}:
{
  flake.nixosModules.core =
    {
      config,
      pkgs,
      lib,
      ...
    }:
    {
      options.features.core = {
        allowUnfree = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Whether to allow all unfree packages globally.";
        };

        unfreePackages = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = "List of unfree packages to allow.";
        };

        trustedUsers = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = "List of users to add to nix.settings.trusted-users.";
        };
      };

      config = {
        time.timeZone = lib.mkDefault "America/New_York";
        i18n.defaultLocale = lib.mkDefault "en_US.UTF-8";
        i18n.extraLocaleSettings = {
          LC_ADDRESS = lib.mkDefault "en_US.UTF-8";
          LC_IDENTIFICATION = lib.mkDefault "en_US.UTF-8";
          LC_MEASUREMENT = lib.mkDefault "en_US.UTF-8";
          LC_MONETARY = lib.mkDefault "en_US.UTF-8";
          LC_NAME = lib.mkDefault "en_US.UTF-8";
          LC_NUMERIC = lib.mkDefault "en_US.UTF-8";
          LC_PAPER = lib.mkDefault "en_US.UTF-8";
          LC_TELEPHONE = lib.mkDefault "en_US.UTF-8";
          LC_TIME = lib.mkDefault "en_US.UTF-8";
        };

        nix.settings = {
          trusted-users = [ "root" ] ++ config.features.core.trustedUsers;
          experimental-features = [
            "nix-command"
            "flakes"
          ];
          sandbox = true;
          show-trace = true;
          auto-optimise-store = true;
          max-jobs = "auto";
          builders-use-substitutes = true;
          # GC during builds when free space drops below 10 GiB, until 50 GiB is free
          min-free = 10 * 1024 * 1024 * 1024;
          max-free = 50 * 1024 * 1024 * 1024;
        };

        nixpkgs.config.allowUnfree = config.features.core.allowUnfree;
        nixpkgs.config.allowUnfreePredicate =
          pkg:
          let
            name = lib.getName pkg;
          in
          lib.elem name config.features.core.unfreePackages
          || lib.any (allowed: lib.hasPrefix allowed name) config.features.core.unfreePackages;

        services.accounts-daemon.enable = true;

        environment.systemPackages = with pkgs; [
          git
          gptfdisk
          micro
          unzip
          wget
          jq
        ];

        home-manager.users = self.lib.applyDesktopHome config (_: {
          # flake-update with bash/fish completions (bash completion is picked up
          # via bash-completion's profile loader, fish via vendor_completions.d
          # on XDG_DATA_DIRS)
          home.packages = [
            self.packages.${pkgs.stdenv.hostPlatform.system}.flake-update
          ];
        });
      };
    };
}
