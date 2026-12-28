{
  self,
  inputs,
  lib,
  ...
}:
{
  flake.nixosModules.gaming =
    {
      config,
      pkgs,
      lib,
      ...
    }:
    let
      cfg = config.features.gaming;

      # Pins a VR package's programs to `vr.gpu`. Each program is wrapped because
      # WiVRn starts applications through systemd, which only passes on PATH.
      onVrGpu =
        package:
        if cfg.vr.gpu == null then
          package
        else
          pkgs.symlinkJoin {
            inherit (package) pname version meta;
            paths = [ package ];
            nativeBuildInputs = [ pkgs.makeWrapper ];
            postBuild = ''
              for program in $out/bin/*; do
                wrapProgram "$program" --set MESA_VK_DEVICE_SELECT "${cfg.vr.gpu}!"
              done

              # Desktop entries can hold absolute paths to the unwrapped programs
              for entry in $out/share/applications/*.desktop; do
                original=$(readlink -f "$entry")
                rm "$entry"
                substitute "$original" "$entry" --replace-quiet "${package}/bin" "$out/bin"
              done
            '';
          };
    in
    {
      imports = [
        inputs.nix-gaming.nixosModules.platformOptimizations
        inputs.nix-citizen.nixosModules.default
      ];

      options.features.gaming = {
        extraCompatPackages = lib.mkOption {
          type = lib.types.listOf lib.types.package;
          default = [ pkgs.proton-ge-bin ];
          description = "Extra Steam compatibility tools, also injected into Heroic's Proton packages.";
        };

        vr = {
          enable = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Enable VR streaming to a standalone headset.";
          };

          runtime = lib.mkOption {
            type = lib.types.enum [
              "wivrn"
              "alvr"
            ];
            default = "wivrn";
            description = "VR streaming runtime. `alvr` (via SteamVR) is deprecated in favour of `wivrn`.";
          };

          gpu = lib.mkOption {
            type = lib.types.nullOr (lib.types.strMatching "[0-9a-f]{4}:[0-9a-f]{4}");
            default = null;
            example = "1002:7480";
            description = ''
              PCI `vendor:device` ID of the GPU that runs WiVRn and WayVR, or `null` for
              the session default. Games must use the same GPU as WiVRn, so give them the
              Steam launch option `MESA_VK_DEVICE_SELECT=<id>! %command%`.
            '';
          };

          wayvr.enable = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Install WayVR, an overlay for using the desktop from inside VR. Needs `vr.enable`.";
          };
        };

        streaming.enable = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable game streaming via Sunshine (with moondeck-buddy firewall rules).";
        };

        starCitizen.enable = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable the Star Citizen (rsi-launcher) module.";
        };
      };

      config = {
        features.core.unfreePackages = [
          "steam"
          "steam-original"
          "steam-run"
          "steam-unwrapped"
          "proton-ge-bin"
          "rsi-launcher"
        ];

        # Steam Configuration
        programs.steam = {
          enable = true;
          remotePlay.openFirewall = true;
          platformOptimizations.enable = true;
          # Proton-RTSP fixes VRChat's video players. It only supports VRChat, so it
          # stays out of `cfg.extraCompatPackages`, which Heroic also uses.
          extraCompatPackages = cfg.extraCompatPackages ++ lib.optional cfg.vr.enable pkgs.proton-rtsp-bin;
        };
        hardware.steam-hardware.enable = true;
        programs.gamescope.enable = true;
        programs.gamemode.enable = true;

        # Windows-style thread synchronisation in the kernel. Proton uses it when
        # /dev/ntsync exists; otherwise it falls back to fsync, which crashes VRChat
        # ("SuspendThread loop failed") on Proton builds older than 11.0-3.
        boot.kernelModules = [ "ntsync" ];

        # Gaming Packages
        environment.systemPackages = [
          pkgs.lact
        ]
        ++ lib.optional (cfg.vr.enable && cfg.vr.wayvr.enable) (onVrGpu pkgs.wayvr);

        # VR Configuration
        services.wivrn = lib.mkIf (cfg.vr.enable && cfg.vr.runtime == "wivrn") {
          enable = true;
          package = onVrGpu pkgs.wivrn;
          openFirewall = true;
          steam = {
            # Lets games in Steam's sandbox find the WiVRn OpenXR runtime
            importOXRRuntimes = true;
            # Use the configured Steam, not a second stock one
            package = config.programs.steam.package;
          };
        };

        # Deprecated: kept as a fallback for WiVRn
        programs.alvr = lib.mkIf (cfg.vr.enable && cfg.vr.runtime == "alvr") {
          enable = true;
          openFirewall = true;
        };
        warnings = lib.optional (
          cfg.vr.enable && cfg.vr.runtime == "alvr"
        ) "features.gaming.vr.runtime = \"alvr\" is deprecated; use \"wivrn\" instead.";

        # Sunshine config
        services.sunshine = lib.mkIf cfg.streaming.enable {
          enable = true;
          capSysAdmin = true;
          openFirewall = true;
          autoStart = false;
        };

        # Rules for moondeck-buddy
        networking.firewall = lib.mkIf cfg.streaming.enable {
          allowedTCPPorts = [ 59999 ];
          allowedUDPPorts = [ 59999 ];
        };

        # Star Citizen config
        programs.rsi-launcher = lib.mkIf cfg.starCitizen.enable {
          # Enables the star citizen module
          enable = true;
          location = "/too/Games/rsi-launcher";
          gamescope = {
            enable = false;
            args = [
              "-W 2560"
              "-H 1600"
            ];
          };
          # umu.enable = true;
          # wine = inputs.nix-citizen.packages.${pkgs.stdenv.hostPlatform.system}.lug-wine-bin;
          package =
            inputs.nix-citizen.packages.${pkgs.stdenv.hostPlatform.system}.rsi-launcher.override
              (prev: {
                hidetray = true;
              });
        };

        # Home-Manager configuration per user
        home-manager.users = self.lib.applyDesktopHome config (username: {
          home.packages = [
            pkgs.prismlauncher
            (pkgs.heroic.override {
              extraPkgs = pkgs: [ pkgs.gamescope ] ++ cfg.extraCompatPackages;
            })
          ];
        });
      };
    };
}
