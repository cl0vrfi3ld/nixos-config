{
  self,
  inputs,
  lib,
  ...
}:
{
  flake.nixosModules.niri =
    {
      config,
      pkgs,
      lib,
      options,
      ...
    }:
    {
      options.features.niri = {
        configPath = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          description = ''
            Store path (as a string) to a config.kdl file.
            Use toString on derivations like pkgs.replaceVars to convert them.
          '';
        };
        shell = lib.mkOption {
          type = lib.types.enum [
            "dms"
            "noctalia"
          ];
          description = "The shell that is being used";
        };
        raltCompose = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = ''
            Make Right Alt the Compose key (xkb `compose:ralt`), enabling
            chords like Compose-s-s for ss and Compose-quote-e for e-acute.

            Off by default because it is not free: the option drops Right Alt
            from the Mod1 modifier set and makes the key emit Multi_key, so
            RAlt-modified shortcuts stop working. Wine games are hit hardest --
            Wine maps X keysyms to scancodes, and Multi_key has no scancode,
            so the key goes dead rather than merely losing its modifier.
          '';
        };
      };

      config = {
        programs.niri = {
          enable = true;
          package = self.packages.${pkgs.stdenv.hostPlatform.system}.myNiri.override {
            configPath = config.features.niri.configPath;
            shell = config.features.niri.shell;
            raltCompose = config.features.niri.raltCompose;
          };
        };
        services.xserver.enable = false;
        environment.systemPackages = lib.mkIf (config.features.niri.shell == "dms") [
          pkgs.xwayland-satellite
        ];
      };
    };

  perSystem =
    {
      pkgs,
      system,
      self',
      ...
    }:
    {
      packages.myNiri =
        pkgs.lib.makeOverridable
          (
            args:
            let
              # Focus the Hermes desktop window if one exists, otherwise launch it.
              # hermes-desktop comes from PATH rather than the store: the Home Manager
              # module wraps it with the service's session token, which this
              # perSystem package can't see. The running window reports app_id
              # "hermes" (unpackaged Electron takes package.json's name); the
              # desktop entry's com.nousresearch.hermes is matched too in case
              # upstream fixes that.
              hermesFocus = pkgs.writeShellApplication {
                name = "hermes-focus-or-launch";
                runtimeInputs = [
                  pkgs.niri
                  pkgs.jq
                ];
                text = ''
                  id=$(niri msg --json windows | jq -r '
                    first(.[] | select(.app_id == "hermes" or .app_id == "com.nousresearch.hermes") | .id) // empty
                  ')
                  if [ -n "$id" ]; then
                    niri msg action focus-window --id "$id"
                  else
                    exec hermes-desktop
                  fi
                '';
              };
              # Focus the Zen Browser window if one exists, otherwise launch it.
              # zen-twilight is spawned by name from PATH: the Home Manager module
              # wraps it (this perSystem package can't see HM config), and
              # niri-session starts from a login shell so per-user bin is on PATH.
              # The running window reports app_id "zen-twilight".
              zenFocus = pkgs.writeShellApplication {
                name = "zen-focus-or-launch";
                runtimeInputs = [
                  pkgs.niri
                  pkgs.jq
                ];
                text = ''
                  id=$(niri msg --json windows | jq -r '
                    first(.[] | select(.app_id == "zen-twilight") | .id) // empty
                  ')
                  if [ -n "$id" ]; then
                    niri msg action focus-window --id "$id"
                  else
                    exec zen-twilight
                  fi
                '';
              };
              noctaliaBindsKdl = toString (
                pkgs.replaceVars ../../dotfiles/niri/noctalia-binds.kdl {
                  noctalia = lib.getExe self'.packages.myNoctalia;
                  ghostty = lib.getExe pkgs.ghostty;
                  hermes = lib.getExe hermesFocus;
                  zen = lib.getExe zenFocus;
                }
              );
            in
            inputs.wrapper-modules.wrappers.niri.wrap {
              inherit pkgs;

              # When a custom config path is provided, set it directly on
              # "config.kdl".path to bypass the wrapper's build-time KDL
              # generation and `niri validate` check. This is necessary
              # because the config may contain runtime `include` directives
              # pointing to files in the user's home directory (e.g. DMS
              # generated themes), which don't exist inside the Nix sandbox.
              "config.kdl".path = lib.mkIf (args.configPath != null) args.configPath;

              extraSettings = [
                {
                  include = lib.mkIf (args.shell == "noctalia") noctaliaBindsKdl;
                }
                {
                  include = lib.mkIf (args.shell == "noctalia") [
                    { optional = true; }
                    "~/.config/niri/noctalia.kdl"
                  ];
                }
              ];

              settings = lib.mkMerge [
                # Always point niri to xwayland-satellite and use the efficient iGPU render node
                {
                  xwayland-satellite.path = lib.getExe pkgs.xwayland-satellite;
                  # Render node numbers are assigned by probe order and are not
                  # stable across boots; the by-path symlink is. A hardcoded
                  # renderD129 would silently select the *dGPU* if numbering flipped.
                  debug."render-drm-device" = "/dev/dri/by-path/pci-0000:c5:00.0-render";
                  # Let the panel drop to its minimum refresh on static content.
                  # `props` renders "eDP-2" as a node argument rather than a
                  # nested child node -- see wrapper-modules' lib/toKdl.nix.
                  output = _: {
                    props = [ "eDP-2" ];
                    content.variable-refresh-rate = _: { };
                  };
                }
                # Right Alt emits Multi_key, so accented characters come from
                # compose chords (RAlt s s -> ß, RAlt " a -> ä). The chord table
                # itself is client-side: libxkbcommon reads it from the locale
                # (en_US.UTF-8), with ~/.XCompose overriding when present.
                (lib.mkIf args.raltCompose {
                  input.keyboard.xkb = {
                    layout = "us";
                    options = "compose:ralt";
                  };
                })
                (lib.mkIf (args.shell == "noctalia") {
                  prefer-no-csd = _: { };
                  window-rule = {
                    geometry-corner-radius = 20;
                    clip-to-geometry = true;
                  };
                  # Noctalia's settings window opens floating at its intended size.
                  window-rules = [
                    {
                      matches = [ { app-id = "^dev\\.noctalia\\.Noctalia$"; } ];
                      open-floating = true;
                      default-column-width.fixed = 1080;
                      default-window-height.fixed = 920;
                    }
                  ];
                  # Blurred wallpaper copy behind the overview ([backdrop] in
                  # noctalia's settings).
                  layer-rules = [
                    {
                      matches = [ { namespace = "^noctalia-backdrop"; } ];
                      place-within-backdrop = true;
                    }
                  ];
                  # Lets notification actions and window activation from
                  # Noctalia focus the target window.
                  debug.honor-xdg-activation-with-invalid-serial = _: { };
                  layout = {
                    gaps = 8;
                  };
                  spawn-at-startup = [
                    (lib.getExe self'.packages.myNoctalia)
                  ];
                  input = {
                    touchpad.natural-scroll = _: { };
                    disable-power-key-handling = _: { };
                  };
                  # Lid-close is handled solely by logind
                  # (services.logind.settings.Login.HandleLidSwitch =
                  # "suspend-then-hibernate"); a niri-side lid-close.spawn here would
                  # race it with a plain suspend, defeating hibernation. Locking
                  # before sleep is instead handled by a systemd
                  # sleep.target-ordered unit (see battery.nix).
                })
              ];
            }
          )
          {
            configPath = null;
            shell = null;
            raltCompose = false;
          };
    };
}
