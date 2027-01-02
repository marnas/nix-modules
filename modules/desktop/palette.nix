# The desktop's design tokens, read by every themed module (Hyprland, waybar,
# tofi, swaync, hyprlock, ghostty, tmux) so a value is written once.
# Colours are bare RRGGBB; the helpers below turn them into what each consumer
# wants. Usage: `p = import ./palette.nix { inherit lib; };`
{ lib }:
let
  channel = hex: i: toString (lib.fromHexString (builtins.substring i 2 hex));
in
rec {
  # Neutral greys, darkest first. Nothing is pure black: surfaces are dark
  # grey and let the blurred wallpaper through (see `alpha`).
  base = "08080a"; # bar
  surface = "121214"; # terminal
  raised = "1e1e21"; # launcher, notifications, control center
  line = "3a3a3e"; # hairlines drawn by terminal programs (tmux)

  white = "ffffff";
  strong = "f8f8f8"; # primary text on a raised surface
  text = "c8c8c8"; # bar text
  muted = "8f8f8f"; # secondary text
  dim = "6b6b6b"; # disabled, off states (ANSI 8)

  # One accent, the terminal's yellow. States reuse the ANSI colours too.
  accent = "f4bf75"; # ANSI 3
  accentBright = "feca88"; # ANSI 11, hover on an accent surface
  ok = "90a959"; # ANSI 2
  bad = "ac4242"; # ANSI 1
  info = "6a9fb5"; # ANSI 4

  # Terminal palette, ANSI 0-15 (base16 default dark).
  ansi = [
    "181818"
    bad
    ok
    accent
    info
    "aa759f"
    "75b5aa"
    "d8d8d8"
    dim
    "c55555"
    "aac474"
    accentBright
    "82b8c8"
    "c28cb8"
    "93d3c3"
    strong
  ];

  # How much of a surface is its own colour; the rest is blurred wallpaper.
  alpha = {
    bar = "0.84";
    terminal = "0.86";
    panel = "0.78"; # launcher and notification popups
    sheet = "0.72"; # control center
  };

  font = {
    ui = "Adwaita Sans";
    mono = "FiraCode Nerd Font";
    size = 13; # px, bar and panels
  };

  radius = {
    window = 10;
    panel = 14; # launcher, popups, control center
    control = 8; # cards, rows, selections
    pill = 6;
  };

  gap = {
    inner = 5; # per window side: 10 between two windows
    outer = 11;
  };

  # Motion, in ms. Hyprland's `speed` is this divided by 100. Everything uses
  # one strong ease-out and nothing overshoots.
  motion = {
    easeOut = [
      [
        0.23
        1
      ]
      [
        0.32
        1
      ]
    ];
    enter = 180;
    exit = 140;
    workspace = 160;
  };

  # "#rrggbb", for CSS and tmux.
  hex = c: "#${c}";
  # "rgba(r, g, b, a)", for GTK CSS; `a` is a string such as "0.84".
  rgba = c: a: "rgba(${channel c 0}, ${channel c 2}, ${channel c 4}, ${a})";
  # "#rrggbbaa", for tofi; `aa` is two hex digits.
  hexA = c: aa: "#${c}${aa}";
  # "rgba(rrggbbaa)", for Hyprland.
  hyprA = c: aa: "rgba(${c}${aa})";
}
