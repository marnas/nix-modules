{ pkgs, lib, ... }:
let
  p = import ./palette.nix { inherit lib; };
in
{
  home.pointerCursor = {
    enable = true;
    gtk.enable = true;
    name = "macOS";
    package = pkgs.apple-cursor;
    size = 24;
  };

  gtk = {
    enable = true;
    cursorTheme = {
      package = pkgs.apple-cursor;
      name = "macOS";
      size = 24;
    };

    # Stock Adwaita, dark. colorScheme also writes the session preference
    # (dconf color-scheme = prefer-dark), which is what libadwaita apps, the
    # settings portal and through it Firefox follow. dconf lives on tmpfs, so
    # it has to be declared: home-manager re-applies it on every activation.
    colorScheme = "dark";
    font = {
      name = p.font.ui;
      package = pkgs.adwaita-fonts;
      size = 11;
    };
    # GTK 3 has Adwaita built in; the package only adds the Adwaita-dark name,
    # for programs that look at the theme name instead of the preference (Qt).
    theme = {
      name = "Adwaita-dark";
      package = pkgs.gnome-themes-extra;
    };
    # Thin-line symbolic icons and soft folders. Folders are yellow, the
    # palette's accent, instead of Adwaita's bright blue; the colour is a
    # build variant of the package (grey was tried and rejected).
    iconTheme = {
      name = "Colloid-Yellow-Dark";
      package = pkgs.colloid-icon-theme.override { colorVariants = [ "yellow" ]; };
    };
    # GTK 4 needs no theme: it only has Adwaita and follows colorScheme.
    # Explicit null because the default still inherits gtk.theme here.
    gtk4.theme = null;
  };

  # libadwaita's accent (switches, selection, suggested buttons). Slate is the
  # one grey in the fixed list; the palette keeps yellow for attention only.
  # GTK 3 Adwaita has no accent setting and stays blue.
  dconf.settings."org/gnome/desktop/interface".accent-color = "slate";

  qt.enable = true;
}
