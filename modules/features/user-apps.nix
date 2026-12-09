{
  self,
  inputs,
  lib,
  ...
}:
{
  flake.nixosModules.user-apps =
    {
      config,
      pkgs,
      lib,
      ...
    }:
    {
      config = {
        features.core.unfreePackages = [
          "obsidian"
        ];

        home-manager.users = self.lib.applyDesktopHome config (
          username:
          let
            selfprivacy-app = inputs.self-privacy.packages.${pkgs.stdenv.hostPlatform.system}.default;
            pano-scrobbler = inputs.pano-scrobbler.packages.${pkgs.stdenv.hostPlatform.system}.default;
            claude-desktop = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.claude-desktop;
            buzz-desktop = self.packages.${pkgs.stdenv.hostPlatform.system}.buzz-desktop;
            # Go 1.27's cgo linker-input check rejects archives carrying LTO
            # bitcode, and the Rust staticlib bundles std objects with .llvmbc
            # sections. Strip them so anytype-heart links. Go regression, fixed
            # on tip (golang/go#83126); a maintainer fix for tantivy-go is also
            # pending in nixpkgs (autrimpo/nixpkgs@af06d49). Drop when either lands.
            anytype = pkgs.anytype.override {
              anytype-heart = pkgs.anytype-heart.override {
                tantivy-go = pkgs.tantivy-go.overrideAttrs (old: {
                  postInstall = (old.postInstall or "") + ''
                    objcopy --remove-section=.llvmbc --remove-section=.llvmcmd \
                      $out/lib/libtantivy_go.a
                  '';
                });
              };
            };
          in
          {
            home.packages = with pkgs; [
              # Utils
              # gearlever
              # usbimager
              wl-clipboard
              selfprivacy-app
              btop-rocm
              # Chat
              fluffychat
              # signal-desktop
              # Internet
              mullvad-browser
              chromium
              nextcloud-client
              # Documents
              libreoffice
              # Notes/Organized Docs and Data
              obsidian
              anytype
              # Studying
              anki
              # Media
              mpv
              vlc
              # obs-studio
              # Game streaming
              moonlight-qt
              # Art/Design
              krita
              # Music
              picard
              chromaprint
              pano-scrobbler
              lrcget
              mixxx
              # ardour
              # tidal-hifi
              sone
              # finamp
              # AI
              claude-desktop
              buzz-desktop
              # other
              # betaflight-configurator
            ];

            # Vesktop/Vencord
            programs.vesktop.enable = true;
            programs.vesktop = {
              # Vesktop rewrites settings.json itself, replacing HM's symlink;
              # merge declared keys into the writable file instead.
              mutableSettings = true;
              settings = {
                arRPC = true;
                checkUpdates = false;
                disableMinSize = true;
                discordBranch = "stable";
                hardwareAcceleration = true;
              };
            };

            # Desktop Entries
            xdg.desktopEntries = {
            };
          }
        );
      };
    };
}
