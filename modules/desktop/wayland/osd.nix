{ pkgs, lib, ... }:
let
  p = import ../palette.nix { inherit lib; };
in
{
  # On-screen volume indicator: a small frosted pill, lower centre of the
  # focused monitor, gone after a second. The volume keys keep calling wpctl
  # (hyprland/binds.nix) and only ask SwayOSD to draw the result.
  #
  # A dedicated OSD rather than a swaync notification: that would be a full
  # 400px card in the notification stack, hidden by Do Not Disturb, with
  # timeouts in whole seconds.
  services.swayosd = {
    enable = true;
    # 0 is the top edge, 0.5 the centre of the screen.
    topMargin = 0.9;
    stylePath = pkgs.writeText "swayosd.css" ''
      window#osd {
        border-radius: ${toString p.radius.panel}px;
        border: 1px solid ${p.rgba p.white "0.13"};
        background: ${p.rgba p.raised p.alpha.panel};
        font-family: "${p.font.ui}";
        font-size: ${toString p.font.size}px;
        font-weight: 500;
        font-feature-settings: "tnum";
      }
      window#osd #container {
        margin: 10px 16px;
      }
      window#osd image {
        color: ${p.hex p.strong};
      }
      window#osd label {
        color: ${p.hex p.text};
      }
      window#osd progressbar {
        min-height: 4px;
        border-radius: 999px;
        background: transparent;
        border: none;
      }
      window#osd trough {
        min-height: inherit;
        border-radius: inherit;
        border: none;
        background: ${p.rgba p.white "0.15"};
      }
      window#osd progress {
        min-height: inherit;
        border-radius: inherit;
        border: none;
        background: ${p.hex p.strong};
      }
    '';
  };

  # Same GTK 4 blur-region workaround as swaync (see swaync.nix), so the layer
  # rule below decides the blur.
  systemd.user.services.swayosd.Service.Environment = [
    "GDK_WAYLAND_DISABLE=ext_background_effect_manager_v1"
  ];

  wayland.windowManager.hyprland.settings.layer_rule = [
    {
      match.namespace = "swayosd";
      blur = true;
      ignore_alpha = 0.3;
    }
  ];
}
