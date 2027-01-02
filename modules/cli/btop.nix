{ ... }:
{
  # btop's default theme paints its own 24-bit colours on an opaque black
  # background. The built-in TTY theme draws with the terminal's 16 ANSI
  # colours instead, so btop takes the desktop palette from the terminal, and
  # without the theme background the terminal's own shows through.
  programs.btop = {
    enable = true;
    settings = {
      color_theme = "TTY";
      theme_background = false;
    };
  };
}
