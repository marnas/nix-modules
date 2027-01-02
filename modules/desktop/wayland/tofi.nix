{ lib, pkgs, ... }:
let
  p = import ../palette.nix { inherit lib; };
in
{
  # A compact frosted panel in the middle of the screen, the same material as
  # the notification popups: Hyprland blurs behind it and skips its animation
  # (layer_rule "launcher" in hyprland/default.nix).
  programs.tofi = {
    enable = true;
    settings = {
      width = 560;
      height = 318;
      anchor = "center";
      corner-radius = p.radius.panel;
      border-width = 1;
      border-color = p.hexA p.white "21";
      outline-width = 0;
      background-color = p.hexA p.raised "c7";

      padding-top = 18;
      padding-bottom = 14;
      padding-left = 20;
      padding-right = 20;

      # A font file instead of a name: tofi then skips Pango and Fontconfig,
      # which is most of its startup time (tofi(5), `font`).
      font = "${pkgs.adwaita-fonts}/share/fonts/Adwaita/AdwaitaSans-Regular.ttf";
      font-size = 12;

      prompt-text = "\"\"";
      placeholder-text = "Search";
      placeholder-color = p.hexA p.white "66";
      text-cursor = true;
      text-cursor-color = p.hexA p.accent "ff";
      input-color = p.hexA p.white "ff";

      num-results = 6;
      result-spacing = 18;
      text-color = p.hexA p.white "99";
      selection-color = p.hexA p.white "ff";
      selection-match-color = p.hexA p.accent "ff";
      selection-background = p.hexA p.white "1f";
      selection-background-padding = "7, 10";
      selection-background-corner-radius = p.radius.control;
    };
  };
}
