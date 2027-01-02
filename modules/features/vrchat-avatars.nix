{
  self,
  inputs,
  lib,
  ...
}:
{
  flake.nixosModules.vrchat-avatars =
    {
      config,
      pkgs,
      lib,
      ...
    }:
    let
      cfg = config.features.vrchat-avatars;

      # Unity 2022 only supports X11, and xwayland-satellite (niri's X11 support)
      # breaks its popups: wrong sizes, no typing in Add Component, no dragging tabs
      # (Supreeeme/xwayland-satellite#278, #286, #464). So Unity gets an X server of
      # its own, shown as one niri window with a small window manager inside. Once
      # those issues are fixed, everything to do with `unityDisplay` can go.
      unityDisplay = 20;

      xwayland = pkgs.xwayland.overrideAttrs (old: {
        postPatch = (old.postPatch or "") + ''
          # Unity only scales by whole numbers, so draw at 2x and let niri shrink it,
          # instead of drawing at the screen's 1.5x
          substituteInPlace hw/xwayland/xwayland-screen.c \
            --replace-fail "return xwl_screen->hidpi;" "return FALSE;"

          # Closing the window would kill Unity without asking to save. Tell the
          # script that started Xwayland instead, which asks Unity to quit.
          substituteInPlace hw/xwayland/xwayland-window.c \
            --replace-fail "GiveUp(0);" "kill(getppid(), SIGUSR2);" \
            --replace-fail "#include <sys/mman.h>" "#include <sys/mman.h>
          #include <signal.h>
          #include <unistd.h>"
        '';
      });

      openboxConfig = pkgs.writeText "unity-openbox.xml" ''
        <?xml version="1.0" encoding="UTF-8"?>
        <openbox_config xmlns="http://openbox.org/3.4/rc">
          <focus><focusNew>yes</focusNew></focus>
          <placement><policy>Smart</policy><center>yes</center></placement>
          <desktops><number>1</number><popupTime>0</popupTime></desktops>
          <theme>
            <name>Clearlooks</name>
            <titleLayout>LC</titleLayout>
            <font place="ActiveWindow"><name>sans</name><size>18</size></font>
            <font place="InactiveWindow"><name>sans</name><size>18</size></font>
          </theme>
          <keyboard>
            <keybind key="A-Tab"><action name="NextWindow"/></keybind>
          </keyboard>
          <mouse>
            <context name="Titlebar">
              <mousebind button="Left" action="Press"><action name="Focus"/><action name="Raise"/></mousebind>
              <mousebind button="Left" action="Drag"><action name="Move"/></mousebind>
              <mousebind button="Left" action="DoubleClick"><action name="ToggleMaximize"/></mousebind>
            </context>
            <context name="Left Right Top Bottom TLCorner TRCorner BLCorner BRCorner">
              <mousebind button="Left" action="Drag"><action name="Resize"/></mousebind>
            </context>
            <context name="Close">
              <mousebind button="Left" action="Click"><action name="Close"/></mousebind>
            </context>
            <context name="Client">
              <mousebind button="Left" action="Press"><action name="Focus"/><action name="Raise"/></mousebind>
            </context>
          </mouse>
          <applications>
            <!-- The main editor window fills the display. Its niri window already has a title. -->
            <application class="Unity" title="* - Unity 20*">
              <decor>no</decor>
              <maximized>yes</maximized>
            </application>
          </applications>
        </openbox_config>
      '';

      # An X server in its own window doesn't share the clipboard, so copy text
      # across both ways. Each side only writes when the text differs, or the two
      # would keep setting each other off.
      toUnity = pkgs.writeShellScript "clipboard-to-unity" ''
        new=$(cat; echo .)
        [ "$new" = "$(xclip -o -selection clipboard 2>/dev/null; echo .)" ] && exit
        printf %s "''${new%.}" | xclip -i -selection clipboard
      '';
      fromUnity = pkgs.writeShellScript "clipboard-from-unity" ''
        while clipnotify -s clipboard; do
          new=$(xclip -o -selection clipboard -t UTF8_STRING 2>/dev/null; echo .)
          [ "$new" = . ] && continue
          [ "$new" = "$(wl-paste --no-newline --type text 2>/dev/null; echo .)" ] && continue
          printf %s "''${new%.}" | wl-copy
        done
      '';

      # Started by the first connection to the display, and stops when Unity has quit
      unitySession = pkgs.writeShellApplication {
        name = "unity-display";
        runtimeInputs = [
          xwayland
          config.programs.niri.package
          pkgs.clipnotify
          pkgs.coreutils
          pkgs.jq
          pkgs.openbox
          pkgs.picom
          pkgs.procps
          pkgs.wl-clipboard
          pkgs.xclip
          pkgs.xdotool
        ];
        text = ''
          export DISPLAY=:${toString unityDisplay}

          # systemd passes the listening socket as file descriptor 3
          Xwayland "$DISPLAY" -listenfd 3 -noreset -hidpi -decorate &
          server=$!
          exec 3<&-
          trap 'kill $(jobs -p) 2>/dev/null || true' EXIT

          ask_to_quit() {
            xdotool search --onlyvisible --name ' - Unity 20' windowquit || true
          }
          trap ask_to_quit USR2

          openbox --config-file ${openboxConfig} &
          # Unity stops drawing while a menu is open. Without a compositor, closed
          # menus stay on screen until it starts again.
          picom --config /dev/null --backend xrender &
          wl-paste --type text --watch ${toUnity} &
          ${fromUnity} &

          # Give the window the full width, like a maximised column
          for _ in $(seq 50); do
            id=$(niri msg --json windows | jq "first(.[] | select(.app_id == \"org.freedesktop.Xwayland\") | .id) // empty") || break
            if [ -n "$id" ]; then
              niri msg action set-window-width --id "$id" 100% || true
              break
            fi
            sleep 0.1
          done

          # Unity restarts itself now and then, so wait until it has been gone a while
          gone=0
          while [ "$gone" -lt 5 ] && kill -0 "$server" 2>/dev/null; do
            sleep 2 &
            wait $! || true
            if pgrep -u "$UID" -x Unity > /dev/null; then gone=0; else gone=$((gone + 1)); fi
          done
        '';
      };

      # GDK_SCALE doubles Unity's panels and menus together, to match the display
      unityArgs = [
        "--set DISPLAY :${toString unityDisplay}"
        "--set GDK_SCALE 2"
      ]
      ++ lib.optional (cfg.gpu != null) ''--set MESA_VK_DEVICE_SELECT "${cfg.gpu}!"'';

      unityhub = pkgs.symlinkJoin {
        inherit (pkgs.unityhub) pname version meta;
        paths = [ pkgs.unityhub ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          wrapProgram $out/bin/unityhub ${toString unityArgs}
        '';
      };

      # ALCOM starts the Unity editor itself, and the editor is a generic Linux
      # binary that only finds its libraries inside Unity Hub's FHS environment.
      # Running ALCOM in there too means the editor inherits it.
      alcom = pkgs.symlinkJoin {
        inherit (pkgs.alcom) pname version meta;
        paths = [ pkgs.alcom ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          rm $out/bin/ALCOM
          makeWrapper ${pkgs.unityhub.fhsEnv}/bin/unityhub-fhs-env $out/bin/ALCOM \
            --add-flags ${lib.getExe pkgs.alcom} ${toString unityArgs}

          # ALCOM only registers itself for "Add to VCC" links when it runs as an
          # AppImage, so add the same handler it would have written
          cat > $out/share/applications/com.anatawa12.vrc_get.desktop <<EOF
          [Desktop Entry]
          Type=Application
          Name=ALCOM
          Exec=ALCOM link %u
          NoDisplay=true
          Terminal=false
          MimeType=x-scheme-handler/vcc
          Categories=Utility;
          EOF
        '';
      };
    in
    {
      options.features.vrchat-avatars.gpu = lib.mkOption {
        type = lib.types.nullOr (lib.types.strMatching "[0-9a-f]{4}:[0-9a-f]{4}");
        default = null;
        example = "1002:7480";
        description = ''
          PCI `vendor:device` ID of the GPU the Unity editor renders on, or `null` for
          the session default. Only applies when Unity uses Vulkan (`-force-vulkan`).
        '';
      };

      config = {
        features.core.unfreePackages = [
          "unityhub"
          "corefonts" # in Unity Hub's FHS environment
        ];

        home-manager.users = self.lib.applyDesktopHome config (username: {
          home.packages = [
            unityhub # installs and licenses the editor
            alcom # VRChat projects and packages, in place of the Creator Companion
            pkgs.vrc-get # the same from a terminal
            pkgs.blender
          ];

          systemd.user.sockets.unity-display = {
            Unit.Description = "X display for the Unity editor";
            Socket.ListenStream = "/tmp/.X11-unix/X${toString unityDisplay}";
            Install.WantedBy = [ "sockets.target" ];
          };
          systemd.user.services.unity-display = {
            Unit.Description = "X display for the Unity editor";
            Service.ExecStart = lib.getExe unitySession;
          };

          xdg.mimeApps.defaultApplications = {
            # Unity Hub's sign-in comes back from the browser through this
            "x-scheme-handler/unityhub" = "unityhub.desktop";
            "x-scheme-handler/vcc" = "com.anatawa12.vrc_get.desktop";
          };
        });
      };
    };
}
