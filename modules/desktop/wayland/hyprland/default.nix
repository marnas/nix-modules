{
  pkgs,
  lib,
  nixModulesInputs,
  config,
  ...
}:
let
  inherit (lib.generators) mkLuaInline;
  # Pure-Lua split-monitor-workspaces library (upstream deprecated the C++
  # plugin); required and set up in extraConfig below.
  smwSrc = nixModulesInputs.split-monitor-workspaces;
  # Keyboard layout comes from the HM-native home.keyboard option so hosts
  # declare it once; plain US when unset.
  keyboard = config.home.keyboard;
  kbLayout = if keyboard == null || keyboard.layout == null then "us" else keyboard.layout;
  kbVariant = if keyboard == null || keyboard.variant == null then "" else keyboard.variant;
  p = import ../../palette.nix { inherit lib; };
  # Hyprland's animation `speed` is the duration in units of 100 ms.
  speed = ms: ms / 100.0;
  animate =
    leaf: ms: extra:
    {
      inherit leaf;
      enabled = true;
      speed = speed ms;
      bezier = "easeOut";
    }
    // extra;
in
{
  imports = [ ./binds.nix ];

  wayland.windowManager.hyprland = {
    enable = true;
    systemd.enable = true;
    configType = "lua";
    package = nixModulesInputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.hyprland;
    portalPackage =
      nixModulesInputs.hyprland.packages.${pkgs.stdenv.hostPlatform.system}.xdg-desktop-portal-hyprland;
    settings = {
      env = [
        {
          _args = [
            "XDG_CURRENT_DESKTOP"
            "Hyprland"
          ];
        }
        {
          _args = [
            "XDG_SESSION_TYPE"
            "wayland"
          ];
        }
        {
          _args = [
            "XDG_SESSION_DESKTOP"
            "Hyprland"
          ];
        }
      ];

      monitor = [
        {
          output = "DP-1";
          mode = "2560x1440@359.98";
          position = "0x0";
          scale = 1;
          # 10-bit so the auto-HDR switch (render:cm_auto_hdr) has a real
          # HDR10 link; at 8-bit Hyprland warns and gradients band.
          bitdepth = 10;
        }
        {
          output = "DP-2";
          mode = "2560x1440@359.98";
          position = "2560x0";
          scale = 1;
          bitdepth = 10;
        }
        {
          output = "HDMI-A-1";
          disabled = true;
        }
      ];

      config = {
        # See https://wiki.hypr.land/Configuring/Basics/Variables/ for more
        general = {
          gaps_in = p.gap.inner;
          gaps_out = p.gap.outer;
          # A 1px light-grey hairline: clear on the focused window, nearly
          # invisible on the others. Focus is carried by it and by the
          # deeper shadow below, never by dimming the unfocused windows.
          border_size = 1;
          col = {
            active_border = p.hyprA p.white "47";
            inactive_border = p.hyprA p.white "14";
          };
          # Please see https://wiki.hypr.land/Configuring/Advanced-and-Cool/Tearing/ before you turn this on
          allow_tearing = false;
        };

        decoration = {
          # Windows are opaque unless the app paints a translucent background
          # itself (ghostty.nix does); those and the layers named in
          # layer_rule below are the only blurred surfaces.
          active_opacity = 1.0;
          inactive_opacity = 1.0;
          fullscreen_opacity = 1.0;
          rounding = p.radius.window;
          blur = {
            enabled = true;
            size = 5;
            passes = 3;
            new_optimizations = true;
            ignore_opacity = true;
          };
          shadow = {
            enabled = true;
            # Light from above; the focused window sits higher than the rest.
            range = 24;
            color = "0x70000000";
            color_inactive = "0x30000000";
            offset = "0 6";
          };
        };

        animations.enabled = true;

        misc = {
          focus_on_activate = true;
          force_default_wallpaper = 0;
          # Lock screen as glass: keep rendering the desktop under the lock
          # surface and blur it (hyprlock config in ../swayidle.nix).
          session_lock_xray = true;
          session_lock_blur = true;
        };

        dwindle = {
          preserve_split = true;
          force_split = 2;
        };

        input = {
          kb_layout = kbLayout;
          kb_variant = kbVariant;
          follow_mouse = 1;
          touchpad = {
            natural_scroll = true;
          };
          sensitivity = -0.8;
          accel_profile = "adaptive";
        };
      };

      curve = [
        {
          _args = [
            "easeOut"
            {
              type = "bezier";
              points = p.motion.easeOut;
            }
          ];
        }
      ];
      # Almost everything here is triggered from the keyboard, many times a
      # day, so motion only confirms what happened: 140-180 ms, one strong
      # ease-out, no overshoot. A window enters from 95% of its size and
      # leaves the same way, a little faster. Every other leaf inherits
      # `global`.
      animation = [
        (animate "global" p.motion.enter { })
        (animate "windowsIn" p.motion.enter { style = "popin 95%"; })
        (animate "windowsOut" p.motion.exit { style = "popin 95%"; })
        (animate "fade" p.motion.exit { })
        (animate "layers" p.motion.exit { })
        (animate "workspaces" p.motion.workspace { style = "slidefade 15%"; })
        # Focus is a state: the border changes colour at once.
        {
          leaf = "border";
          enabled = false;
        }
      ];

      window_rule = [
        # Don't let swayidle lock/dpms while any window is fullscreen
        {
          match.class = ".*";
          idle_inhibit = "fullscreen";
        }
        # Hide the ghost 32x32 XWayland window xembedsniproxy uses to host
        # XEmbed tray icons (Java/Wine apps). Older Hyprland exposed it with
        # an empty class, 0.56 reports "xembedsniproxy" - match both.
        # Invisible is not enough: it still counts as a window, so the
        # workspace it lands on shows up occupied-but-empty in the bar. Park
        # it on a special workspace nobody opens, without focus.
        {
          match = {
            xwayland = true;
            class = "^(xembedsniproxy)?$";
            title = "^$";
          };
          workspace = "special:xembed silent";
          no_focus = true;
          opacity = "0.0 override";
          no_blur = true;
          float = true;
        }
      ];

      layer_rule = [
        # The bar: near-black, slightly translucent over the blurred wallpaper.
        {
          match.namespace = "waybar";
          blur = true;
        }
        # The launcher is opened from the keyboard: it appears, it does not
        # animate. ignore_alpha keeps the blur inside its rounded corners.
        {
          match.namespace = "launcher";
          blur = true;
          ignore_alpha = 0.3;
          no_anim = true;
        }
        # swaync control center and popups: frosted glass (the CSS bg is
        # translucent). Both surfaces are larger than what they paint (the
        # control center covers the whole output as a click-catcher), so blur
        # only pixels above a real alpha, not the invisible backdrop.
        {
          match.namespace = "swaync-control-center";
          blur = true;
          ignore_alpha = 0.3;
        }
        {
          match.namespace = "swaync-notification-window";
          blur = true;
          ignore_alpha = 0.3;
        }
      ];

      gesture = [
        {
          fingers = 3;
          direction = "horizontal";
          action = "workspace";
        }
      ];

      # Everything in the start hook: top-level hl.exec_cmd runs at config
      # parse time, which at boot is before the compositor is up (spawned
      # clients die without a Wayland socket).
      on = [
        {
          _args = [
            "hyprland.start"
            (mkLuaInline ''
              function()
                hl.exec_cmd("1password --silent")
                hl.exec_cmd("fcitx5 --replace -d --disable classicui")
                hl.exec_cmd("${pkgs.swaybg}/bin/swaybg -o DP-1 -i ${config.home.homeDirectory}/Pictures/wallpapers/Ocean_Spray_-_MacBook_Wallpaper.jpg --mode fill")
                hl.exec_cmd("${pkgs.swaybg}/bin/swaybg -o DP-2 -i ${config.home.homeDirectory}/Pictures/wallpapers/Wallpaper2.jpg --mode fill")
                hl.exec_cmd("hyprctl setcursor ${config.gtk.cursorTheme.name} ${toString config.gtk.cursorTheme.size}")
              end'')
          ];
        }
      ];
    };

    extraConfig = ''
      package.path = package.path .. ";${smwSrc}/lua/?.lua"
      local smw = require("split-monitor-workspaces")
      smw.setup({
        workspace_count = 5,
        enable_persistent_workspaces = false,
        monitor_priority = { "DP-1", "DP-2" },
      })

      for i = 1, smw.get_amount_of_workspaces() do
        local n = tostring(i)
        hl.bind("SUPER + " .. n, smw.workspace(n))
        hl.bind("SUPER + SHIFT + " .. n, smw.move_to_workspace(n))
      end
    '';
  };
}
