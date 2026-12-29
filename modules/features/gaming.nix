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

      # GameMode hook that puts `vr.gpu` in its VR power profile while a game runs
      # on WiVRn. The default profile drops clocks between frames, which can make
      # VR stutter under load.
      vrPowerProfile = pkgs.writeShellScript "vr-power-profile" ''
        for card in "''${DRM_CLASS_DIR:-/sys/class/drm}"/card*/device; do
          [ -r "$card/pp_power_profile_mode" ] || continue
          read -r vendor < "$card/vendor"
          read -r device < "$card/device"
          [ "''${vendor#0x}:''${device#0x}" = "${toString cfg.vr.gpu}" ] || continue

          case "$1" in
            start)
              # Leave flat games on the default profile. WiVRn leaves its socket
              # file behind when it closes, so check that something is using it.
              [[ $(< /proc/net/unix) == *"/wivrn/comp_ipc"* ]] || exit 0

              # Profile numbers differ between GPUs, so look it up by name
              modes=$(< "$card/pp_power_profile_mode")
              if [[ $modes =~ ([0-9]+)[[:space:]]+VR([^[:alnum:]_]|$) ]]; then
                echo manual > "$card/power_dpm_force_performance_level"
                echo "''${BASH_REMATCH[1]}" > "$card/pp_power_profile_mode"
              fi
              ;;
            end)
              # The profile can only be changed in manual mode
              read -r level < "$card/power_dpm_force_performance_level"
              if [ "$level" = manual ]; then
                echo 0 > "$card/pp_power_profile_mode"
                echo auto > "$card/power_dpm_force_performance_level"
              fi
              ;;
          esac
        done
      '';

      # WayVR panel with music controls, and the script that keeps it up to date.
      # Patched to use this Python, as WayVR and systemd may not have one on PATH.
      wayvrMusicPanel = pkgs.runCommandLocal "wayvr-music-panel" { buildInputs = [ pkgs.python3 ]; } ''
        cp -r --no-preserve=ownership ${../../dotfiles/wayvr/music} $out
        chmod -R u+w $out
        patchShebangs --host $out/watch.py
      '';
      useMusicPanel = cfg.vr.enable && cfg.vr.wayvr.enable && cfg.vr.wayvr.musicPanel.enable;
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

          wayvr = {
            enable = lib.mkOption {
              type = lib.types.bool;
              default = false;
              description = "Install WayVR, an overlay for using the desktop from inside VR. Needs `vr.enable`.";
            };

            musicPanel.enable = lib.mkOption {
              type = lib.types.bool;
              default = false;
              description = "Add a WayVR panel with music controls and the current track. Needs `vr.wayvr.enable`.";
            };
          };

          beatsaber-modding.enable = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Install BSManager, a Beat Saber version and mod manager. Needs `vr.enable`.";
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
        programs.gamemode.settings.custom = lib.mkIf (cfg.vr.enable && cfg.vr.gpu != null) {
          start = "${vrPowerProfile} start";
          end = "${vrPowerProfile} end";
        };
        # Lets the hook above, which runs as the user, change the GPU's profile
        services.udev.extraRules = lib.mkIf (cfg.vr.enable && cfg.vr.gpu != null) (
          let
            ids = lib.splitString ":" cfg.vr.gpu;
            files = "$sys$devpath/device/power_dpm_force_performance_level $sys$devpath/device/pp_power_profile_mode";
            match = ''ACTION=="add", SUBSYSTEM=="drm", KERNEL=="card[0-9]", ATTRS{vendor}=="0x${lib.head ids}", ATTRS{device}=="0x${lib.last ids}"'';
          in
          ''
            ${match}, RUN+="${pkgs.coreutils}/bin/chgrp gamemode ${files}", RUN+="${pkgs.coreutils}/bin/chmod g+w ${files}"
          ''
        );

        # Windows-style thread synchronisation in the kernel. Proton uses it when
        # /dev/ntsync exists; otherwise it falls back to fsync, which crashes VRChat
        # ("SuspendThread loop failed") on Proton builds older than 11.0-3.
        boot.kernelModules = [ "ntsync" ];

        # Gaming Packages
        environment.systemPackages = [
          pkgs.lact
        ]
        ++ lib.optional (cfg.vr.enable && cfg.vr.wayvr.enable) (onVrGpu pkgs.wayvr)
        # Beat Saber inherits the GPU choice when BSManager launches it
        ++ lib.optional (cfg.vr.enable && cfg.vr.beatsaber-modding.enable) (onVrGpu pkgs.bs-manager);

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

          # Only the panel's own files are linked, as WayVR saves its settings beside them
          xdg.configFile = lib.mkIf useMusicPanel {
            "wayvr/theme/gui/music".source = wayvrMusicPanel;
            "wayvr/conf.d/music.yaml".text = ''
              custom_panels:
                - "music"
            '';
          };

          # Panels can't fetch the track by themselves, so this sends it to WayVR
          systemd.user.services.wayvr-music = lib.mkIf useMusicPanel {
            Unit.Description = "Track info for the WayVR music panel";
            Service = {
              ExecStart = "${wayvrMusicPanel}/watch.py";
              Restart = "on-failure";
              RestartSec = 5;
            };
            Install.WantedBy = [ "default.target" ];
          };
        });
      };
    };
}
