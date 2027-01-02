{
  lib,
  pkgs,
  ...
}:
let
  p = import ./palette.nix { inherit lib; };
  isLinux = pkgs.stdenv.hostPlatform.isLinux;
in
{

  programs.ghostty = {
    enable = true;
    enableFishIntegration = true;

    # The source `ghostty` package is unavailable on darwin; use the official
    # binary repack there.
    package = if pkgs.stdenv.hostPlatform.isDarwin then pkgs.ghostty-bin else pkgs.ghostty;

    settings = {
      # Font configuration
      font-family = p.font.mono;
      font-size = 11;

      # Use fish as the default shell
      command = "${pkgs.fish}/bin/fish";

      # Scrollback
      scrollback-limit = 10000;

      # macOS specific
      macos-option-as-alt = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin "left";
      # Hide titlebar but keep rounded corners + native borders (so JankyBorders' round style aligns).
      macos-titlebar-style = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin "hidden";

      # Colours from ./palette.nix (base16 default dark, as before).
      foreground = "d8d8d8";
      cursor-color = "d8d8d8";
      cursor-style-blink = true;
      palette = lib.imap0 (i: c: "${toString i}=#${c}") p.ansi;

      # The Linux desktop look: a dark grey, slightly translucent terminal
      # (the compositor blurs behind it; hyprland/default.nix) with room
      # inside its rounded corners. macOS keeps the opaque #181818 and the
      # default padding: nothing there was asked to change.
      background = if isLinux then p.surface else "181818";
      background-opacity = lib.mkIf isLinux p.alpha.terminal;
      # Needed for the blur, not a style choice: GTK 4.24 binds
      # ext-background-effect-v1 on every surface with an empty region, and
      # Hyprland 0.57 takes an empty region as "no blur here" whatever
      # decoration.blur says. With this on, Ghostty declares its whole window.
      background-blur = lib.mkIf isLinux true;
      window-padding-x = lib.mkIf isLinux 12;
      # The rows rarely divide the window height exactly. Unbalanced, the
      # whole remainder (up to one row) lands under the last line on top of
      # the padding; balanced, it is shared between top and bottom.
      window-padding-y = lib.mkIf isLinux 6;
      window-padding-balance = lib.mkIf isLinux true;

      # Disable bottom toast notifications
      app-notifications = false;

      # URL handling - Ctrl+click to open URLs in default browser
      link-url = true;

      # Keybindings
      keybind = [
        "ctrl+tab=text:⌐"
        "ctrl+shift+tab=text:¬"
      ];
    };
  };

}
