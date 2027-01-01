# Noctalia v5 settings, rendered to TOML by the nix-wrapper-modules `noctalia`
# wrapper (see ./default.nix). Ported by hand from the v4 (noctalia-shell)
# settings.json: v5 does not migrate v4 config.
#
# The underscore prefix keeps import-tree from loading this as a flake module.
#
# The rendered file is the read-only base layer. Changes made in the Settings
# GUI land in ~/.local/state/noctalia/settings.toml, which wins over this file;
# delete keys there if a value here seems to be ignored. Check this file with
# `noctalia config validate "$(nix build .#myNoctalia --print-out-paths)/noctalia/settings.toml"`.
{
  shell = {
    font_family = "DejaVu Sans";
    avatar_path = "~/.face";
    telemetry_enabled = false;

    shadow.direction = "down_right";

    # v4 panels sat at 0.93 opacity; "soft" is the nearest v5 mode.
    panel.transparency_mode = "soft";

    # The 11-icon category strip is what made the launcher look busy;
    # Tab still toggles it while the launcher is open. Set compact = true
    # for single-line rows without descriptions.
    launcher.categories = false;
    launcher.default_view = "pinned";
    launcher.pinned = [
      "zen-twilight"
      "dev.zed.Zed"
      "SONE"
      "org.kde.dolphin"
      "com.mitchellh.ghostty"
      "vesktop"
      "anytype"
      "hermes"
      "com.nousresearch.hermes"
    ];

    # v4 power menu: every entry behind a 10 s countdown, keys 1 to 7.
    # v5 has no built-in hibernate action, so it is a plain command row.
    session.actions =
      map
        (
          a:
          {
            countdown_seconds = 10;
          }
          // a
        )
        [
          {
            action = "lock";
            shortcut = "1";
          }
          {
            action = "suspend";
            shortcut = "2";
          }
          {
            action = "command";
            label = "Hibernate";
            glyph = "hibernate";
            command = "systemctl hibernate";
            shortcut = "3";
          }
          {
            action = "reboot";
            shortcut = "4";
          }
          {
            action = "logout";
            shortcut = "5";
          }
          {
            action = "shutdown";
            shortcut = "6";
          }
          # Not `reboot_uefi`: the 5.2 release this host runs doesn't know it.
          {
            action = "command";
            label = "Firmware";
            command = "systemctl reboot --firmware-setup";
            shortcut = "7";
          }
        ];
  };

  theme = {
    mode = "dark";
    source = "wallpaper";
    wallpaper_scheme = "faithful";
    templates = {
      builtin_ids = [
        "niri" # writes ~/.config/niri/noctalia.kdl, optionally included by niri.nix
        "qt"
        "gtk3"
        "gtk4"
        "btop"
        "ghostty"
        "kcolorscheme"
      ];
      community_ids = [
        "zed"
        "zen-browser"
        "yazi"
        "discord"
        "steam"
        "vscode"
      ];
    };
  };

  wallpaper = {
    enabled = true;
    directory = "~/Wallpapers/Desktop";
    fill_mode = "crop";
    fill_color = "#000000";
    transition = [
      "fade"
      "disc"
      "stripes"
      "wipe"
      "honeycomb"
    ];
    transition_duration = 1500;
    edge_smoothness = 5.0e-2;
    automation = {
      enabled = true;
      interval_seconds = 13200;
      order = "random";
    };
  };

  # Blurred wallpaper in niri's overview; pairs with the noctalia-backdrop
  # layer-rule in niri.nix.
  backdrop = {
    enabled = true;
    blur_intensity = 0.4;
    tint_intensity = 0.6;
  };

  lockscreen = {
    # Lock-before-sleep (logind PrepareForSleep, including lid close) is on by
    # default in v5; this replaces the old lock-before-sleep user unit.
    lock_before_suspend = true;
    blur_intensity = 0.0;
    tint_intensity = 0.0;
    transition = [ ];
  };

  idle = {
    pre_action_fade_seconds = 5.0;
    behavior_order = [
      "screen-off"
      "lock"
      "suspend"
    ];
    behavior = {
      screen-off = {
        timeout = 600;
        action = "screen_off";
        enabled = true;
      };
      lock = {
        timeout = 660;
        action = "lock";
        enabled = true;
      };
      suspend = {
        timeout = 1800;
        # The built-in suspend action never hibernates. `systemctl sleep` is
        # suspend-then-hibernate, or plain suspend if hibernation is unavailable.
        action = "command";
        command = "systemctl sleep";
        enabled = true;
      };
    };
  };

  nightlight = {
    enabled = true;
    temperature_day = 6500;
    temperature_night = 3330;
  };

  location.auto_locate = true;

  weather = {
    enabled = true;
    unit = "celsius";
    effects = true;
  };

  notification = {
    position = "top_right";
    layer = "overlay";
  };

  osd = {
    position = "top_right";
    hide_delay_ms = 2000;
  };

  audio.enable_sounds = false;

  # Control center shortcuts are left at v5's default set (wifi, bluetooth,
  # caffeine, nightlight, notification, power_profile), which is the v4 set
  # minus the wallpaper and performance-mode buttons.

  bar.main = {
    # v4 "simple" bar: full-length, flush to the edge, concave outer corners.
    position = "left";
    background_opacity = 0.93;
    thickness = 45;
    margin_ends = 0;
    margin_edge = 0;
    # Square on the screen edge, rounded on the inner edge. With
    # concave_edge_corners the inner corners flare out along the top and bottom
    # screen edges (v4's "outer corners"); set it false for plain convex
    # rounding instead. The radius is capped at half the thickness.
    radius = 0;
    radius_top_right = 20;
    radius_bottom_right = 20;
    concave_edge_corners = true;
    capsule = true;
    widget_spacing = 6;

    start = [
      "control-center"
      "tray"
      "clock"
      "media"
      "todo"
    ];
    center = [
      "workspaces"
      "launcher"
      "privacy"
    ];
    end = [
      "notifications"
      "battery"
      "volume"
      "brightness"
      "matrix"
      "cpu"
      "ram"
      "clipboard"
      "tailscale"
    ];
  };

  widget = {
    workspaces = {
      label_source = "id";
      max_label_chars = 2;
      labels_only_when_occupied = true;
      hide_when_empty = false;
      focused_color = "primary";
      occupied_color = "secondary";
      empty_color = "secondary";
    };
    clock = {
      format = "{:%H:%M %a, %b %d}";
      vertical_format = "{:%H\n%M\n-\n%d\n%m}";
      tooltip_format = "{:%H:%M %a, %b %d}";
    };
    media = {
      artist_first = true;
      hide_when_no_media = true;
    };
    # v4 "graphic-clean" was a small icon; v5's graphic mode draws a tall
    # battery body on a vertical bar, so use the glyph instead.
    battery = {
      display_mode = "glyph";
      show_label = false;
    };
    # v4 showed volume and brightness values on hover only.
    volume.show_label = false;
    brightness.show_label = false;
    cpu = {
      type = "sysmon";
      stat = "cpu_usage";
      show_value = false;
    };
    ram = {
      type = "sysmon";
      stat = "ram_used";
      show_value = false;
    };
    # v4's plugin drew idle icons in colour "none"; hiding them matches that.
    privacy.hide_inactive = true;
    notifications.hide_when_no_unread = false;
    todo = {
      type = "nightwatch75/todo:todo";
      show_label = false;
    };
    tailscale.type = "davemhammer/tailscale:status";
    matrix.type = "cl0vr/arcdeck:matrix";
  };

  # v4's clipper plugin is covered by the built-in clipboard widget, and
  # privacy-indicator by the built-in privacy widget.
  plugins.enabled = [
    "nightwatch75/todo"
    "davemhammer/tailscale"
    # installed by features/arcdeck.nix
    "cl0vr/arcdeck"
  ];
}
