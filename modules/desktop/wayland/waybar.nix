{
  lib,
  config,
  pkgs,
  ...
}:
let
  cfg = config.nixModules.waybar;
  swaync-client = lib.getExe' config.services.swaync.package "swaync-client";
  tailscale-exit = lib.getExe pkgs.tailscale-exit;
  p = import ../palette.nix { inherit lib; };
in
{
  options.nixModules.waybar.tailscale.enable = lib.mkEnableOption ''
    a Tailscale exit-node indicator in the bar (needs overlays.additions and
    the tailscale operator pref set to the user; see pkgs/tailscale-exit)
  '';

  config.programs.waybar = {
    enable = true;
    # Waybar 0.16.0 looks for "configProvider: lua" in "systeminfo", which
    # Hyprland 0.57.0 no longer prints, so it sends legacy dispatches and
    # workspace clicks fail. Upstream PR 5421 (unmerged on 2026-12-29) probes
    # with a no-op "eval" instead, which also covers older Hyprland. Drop once
    # the packaged waybar includes it or another fix for this.
    # https://github.com/Alexays/Waybar/pull/5421
    package = pkgs.waybar.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [
        (pkgs.fetchpatch {
          name = "waybar-hyprland-detect-lua-with-eval.patch";
          url = "https://github.com/Alexays/Waybar/commit/00190ed0c275e89ad7323e1cf92d6a22e9b106b3.patch";
          hash = "sha256-5Nk2ESqI1dAWBg58xK8fm9uSYNvorwD/kA0lqnxVY2A=";
        })
      ];
    });
    systemd.enable = true;
    settings = [
      {
        height = 26;
        modules-left = [ "hyprland/workspaces" ];
        # No separator characters: the modules are set apart by spacing alone
        # (one margin for all of them, in the style below).
        modules-right = [
          "tray"
          # Hidden while no controller is connected.
          "upower"
        ]
        ++ lib.optionals cfg.tailscale.enable [ "custom/tailscale" ]
        ++ [
          "custom/fcitx5"
          "pulseaudio"
          "custom/notification"
          "clock"
        ];
        # Exit-node indicator: "direct" = tailnet up, no exit node; "IE Dublin"
        # = routing through that node (class exit / exit-offline); "off" = down.
        # Clicks go through tailscale-exit, which refreshes the module with
        # SIGRTMIN+9; the interval only catches changes made elsewhere.
        "custom/tailscale" = lib.mkIf cfg.tailscale.enable {
          exec = "${tailscale-exit} status";
          return-type = "json";
          interval = 10;
          signal = 9;
          on-click = "${tailscale-exit} toggle";
          on-click-right = "${tailscale-exit} pick";
          on-click-middle = "${tailscale-exit} updown";
        };
        # Control-center toggle. `swaync-client -swb` streams JSON on every
        # notification/dnd change; the state lands in the CSS class
        # (none | notification | dnd-none | dnd-notification | inhibited-*).
        "custom/notification" = {
          # A bell: outline when empty, filled with unread, crossed out on
          # Do Not Disturb or while an app inhibits notifications.
          format = "{icon}";
          format-icons = {
            none = "󰂜";
            notification = "󰂚";
            dnd-none = "󰪑";
            dnd-notification = "󰂛";
            inhibited-none = "󰪑";
            inhibited-notification = "󰂛";
            dnd-inhibited-none = "󰪑";
            dnd-inhibited-notification = "󰂛";
          };
          return-type = "json";
          exec = "${swaync-client} -swb";
          on-click = "${swaync-client} -t -sw";
          on-click-right = "${swaync-client} -d -sw";
          escape = true;
          tooltip = false;
        };
        "hyprland/workspaces" = {
          format = "{icon}";
          tooltip = false;
          disable-scroll = true;
          format-icons = {
            "6" = "1";
            "7" = "2";
            "8" = "3";
            "9" = "4";
            "10" = "5";
            "11" = "1";
            "12" = "2";
            "13" = "3";
            "14" = "4";
            "15" = "5";
          };
        };
        "custom/fcitx5" = {
          # Event-driven: refreshed on demand via SIGRTMIN+8, fired by the
          # input-method toggle keybind (see hyprland/binds.nix). No polling.
          exec = "fcitx5-remote -n | awk '/keyboard/{print \"<b>en</b>\"} /mozc/{print \"<b>あ</b>\"}'";
          signal = 8;
          tooltip = false;
        };
        pulseaudio = {
          format = "{icon} {volume}%";
          format-bluetooth = "{icon} {volume}% {format_source}";
          format-bluetooth-muted = "󰖁 {volume}% {format_source}";
          format-muted = "󰖁 {volume}%";
          format-icons = {
            headphone = "";
            default = [
              ""
              " "
              "  "
            ];
          };
          # Mute toggle on the default sink; matches the XF86AudioMute bind
          # (hyprland/binds.nix). Scrolling still adjusts the volume.
          on-click = "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle";
          tooltip = false;
        };
        clock = {
          # tooltip-format = "<big>{:%B %Y}</big>\n<tt><small>{calendar}</small></tt>";
          format = "{:%a , %d %b %H:%M}";
          interval = 1;
          tooltip = false;
        };
        # Xbox controller battery, as the pad reports it over Bluetooth LE
        # (BlueZ battery service -> upower). The level is coarse: it read 100%
        # after 3-4 h of play (2027-01-02).
        upower = {
          model = "Xbox Wireless Controller";
          format = "󰊴  {percentage}";
          show-icon = false;
          hide-if-empty = true;
          tooltip = false;
        };
        tray = {
          icon-size = 18;
          spacing = 7;
          reverse-direction = true;
          tooltip = false;
        };
      }
    ];

    # Tokens come from ../palette.nix. The bar is near-black and slightly
    # translucent; Hyprland blurs what is behind it (layer_rule "waybar" in
    # hyprland/default.nix). Bar text is dimmed: it is always on screen.
    style = ''
      * {
        border: none;
        border-radius: 0;
        font-family: "${p.font.ui}";
        font-size: ${toString p.font.size}px;
        font-weight: 500;
        /* Fixed-width digits: the clock and the volume never nudge their
           neighbours when a number changes. */
        font-feature-settings: "tnum";
        min-height: 0;
      }

      window#waybar {
        background: ${p.rgba p.base p.alpha.bar};
        border-bottom: 1px solid ${p.rgba p.white "0.06"};
        color: ${p.hex p.text};
      }

      tooltip {
        background: ${p.rgba p.raised "0.96"};
        border: 1px solid ${p.rgba p.white "0.13"};
        border-radius: ${toString p.radius.control}px;
      }

      tooltip label {
        color: ${p.hex p.strong};
      }

      #workspaces {
        margin-left: 6px;
      }

      /* Switching workspace is a keyboard action: the pill moves at once. */
      #workspaces button {
        box-shadow: none;
        text-shadow: none;
        border: none;
        border-radius: ${toString p.radius.pill}px;
        min-width: 0;
        padding: 0 7px;
        margin: 3px 1px;
        color: ${p.hex p.text};
        background: transparent;
        transition: none;
      }

      window .modules-left #workspaces button:hover {
        background: ${p.rgba p.white "0.08"};
        color: ${p.hex p.strong};
      }

      /* The active workspace: a grey pill behind the number. */
      window .modules-left #workspaces button.active:hover,
      window .modules-left #workspaces button.active {
        color: ${p.hex p.white};
        background: ${p.rgba p.white "0.15"};
      }

      /* One rhythm for every module on the right; no separators. */
      window .modules-right #tray,
      window .modules-right #upower,
      window .modules-right #custom-tailscale,
      window .modules-right #custom-fcitx5,
      window .modules-right #pulseaudio,
      window .modules-right #custom-notification,
      window .modules-right #clock {
        border: none;
        padding: 0;
        margin: 0 9px;
      }

      window .modules-right #clock {
        margin-right: 12px;
      }

      /* Muted keeps the same layout so the bar does not reflow; the state
         shows as the dimmed grey used for every off state. */
      window .modules-right #pulseaudio.muted {
        color: ${p.hex p.dim};
      }

      window #custom-fcitx5 {
        min-width: 18px;
        font-size: 12px;
      }

      /* States in the terminal's ANSI palette: green 2, red 1, bright
         black 8. */
      window #custom-tailscale.exit {
        color: ${p.hex p.ok};
      }
      window #custom-tailscale.exit-offline {
        color: ${p.hex p.bad};
      }
      window #custom-tailscale.down {
        color: ${p.hex p.dim};
      }

      /* The bell is the bar's one accent. Unread notifications put the
         workspace pill behind it (the padding is always there, so nothing
         moves when it appears); Do Not Disturb dims it. */
      window .modules-right #custom-notification {
        font-size: 14px;
        color: ${p.hex p.accent};
        border-radius: ${toString p.radius.pill}px;
        padding: 0 7px;
        margin: 3px 2px;
      }
      window #custom-notification.notification,
      window #custom-notification.inhibited-notification {
        background: ${p.rgba p.white "0.15"};
      }
      window #custom-notification.dnd-none,
      window #custom-notification.dnd-notification,
      window #custom-notification.dnd-inhibited-none,
      window #custom-notification.dnd-inhibited-notification {
        color: ${p.hex p.dim};
      }
    '';
  };
}
