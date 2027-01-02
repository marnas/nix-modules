{ pkgs, lib, ... }:
let
  p = import ../palette.nix { inherit lib; };

  hyprlock = "${pkgs.hyprlock}/bin/hyprlock";
  hyprctl = "${pkgs.hyprland}/bin/hyprctl";
  pgrep = "${pkgs.procps}/bin/pgrep";

  # The lock screen is the same glass as the bar and the launcher: hyprlock
  # draws a translucent sheet and Hyprland keeps rendering and blurs the
  # desktop behind it (misc.session_lock_xray/_blur, hyprland/default.nix).
  # No screenshot is taken at any point.
  #
  # For a static backdrop instead (nothing of the desktop shows): turn the two
  # misc options off and give background a `path = /path/to/wallpaper.png`
  # with `blur_passes = 3` and an opaque `color`.
  hyprlockConf = pkgs.writeText "hyprlock.conf" ''
    general {
      compositor_fade = true
      disable_screencopy = true
      hide_cursor = true
      ignore_empty_input = true
    }

    animations {
      enabled = true
      bezier = easeOut, ${lib.concatMapStringsSep ", " toString (lib.flatten p.motion.easeOut)}
      animation = fadeIn, 1, ${toString (p.motion.enter / 100.0)}, easeOut
      animation = fadeOut, 1, ${toString (p.motion.exit / 100.0)}, easeOut
    }

    background {
      monitor =
      path =
      color = ${p.rgba p.base "0.6"}
    }

    label {
      monitor =
      text = $TIME
      color = ${p.rgba p.strong "1.0"}
      font_size = 88
      font_family = ${p.font.ui}
      position = 0, 150
      halign = center
      valign = center
    }

    label {
      monitor =
      text = cmd[update:60000] ${pkgs.coreutils}/bin/date +"%A, %-d %B"
      color = ${p.rgba p.text "1.0"}
      font_size = 15
      font_family = ${p.font.ui}
      position = 0, 60
      halign = center
      valign = center
    }

    input-field {
      monitor =
      size = 300, 46
      rounding = ${toString p.radius.panel}
      outline_thickness = 1
      outer_color = ${p.rgba p.white "0.13"}
      inner_color = ${p.rgba p.raised p.alpha.panel}
      font_color = ${p.rgba p.strong "1.0"}
      font_family = ${p.font.ui}
      placeholder_text = <span foreground="##${p.muted}">Password</span>
      fail_text = <span foreground="##${p.strong}">$FAIL</span>
      check_color = ${p.rgba p.accent "1.0"}
      fail_color = ${p.rgba p.bad "1.0"}
      capslock_color = ${p.rgba p.accent "1.0"}
      fade_on_empty = false
      dots_size = 0.2
      position = 0, -40
      halign = center
      valign = center
    }
  '';

  # pgrep -x matches the 15-char comm field, so pass the bare name, not the store path
  isLocked = "${pgrep} -x hyprlock";
  # The guard used to be vital: swaylock took screenshots before locking, a
  # DPMS-off output never delivered one, and a second swaylock hung the whole
  # idle loop. hyprlock takes no screenshot here and Hyprland denies a second
  # locker anyway (allow_session_lock_restore is off), so the hang is gone. The
  # guard stays because it is cheap, it saves starting a GPU client just to be
  # refused every time the timer re-fires, and the 20 s DPMS timeout below
  # needs the same check.
  #
  # hyprlock stays in the foreground until unlock, and swayidle (-w) waits for
  # its commands: start it in the background and return once Hyprland reports
  # the session locked, so before-sleep still holds the suspend until then.
  # The config is passed by store path: hyprlock refuses to lock without one.
  lockCommand = pkgs.writeShellScript "lock" ''
    ${isLocked} >/dev/null && exit 0
    ${hyprlock} --config ${hyprlockConf} &
    for _ in {1..50}; do
      [ "$(${hyprctl} locked)" = true ] && exit 0
      ${pkgs.coreutils}/bin/sleep 0.1
    done
    exit 1
  '';
  # With configType = "lua", `hyprctl dispatch` evaluates its argument as a
  # Lua dispatcher expression — the old hyprlang `dpms off` syntax is a Lua
  # syntax error. Wrapped in scripts so the quoting survives escapeShellArgs
  # + systemd ExecStart parsing + swayidle's `sh -c`.
  dpmsOff = pkgs.writeShellScript "dpms-off" ''
    exec ${hyprctl} dispatch 'hl.dsp.dpms({ action = "off" })'
  '';
  dpmsOn = pkgs.writeShellScript "dpms-on" ''
    exec ${hyprctl} dispatch 'hl.dsp.dpms({ action = "on" })'
  '';
in
{
  # So a bare `hyprlock` finds the same config.
  xdg.configFile."hypr/hyprlock.conf".source = hyprlockConf;

  services.swayidle = {
    enable = true;
    timeouts = [
      {
        timeout = 600;
        command = "${lockCommand}";
      }
      {
        timeout = 620;
        command = "${dpmsOff}";
        resumeCommand = "${dpmsOn}";
      }
      # Fires within the lock-to-dpms window if the session was locked manually
      {
        timeout = 20;
        command = "${isLocked} && ${dpmsOff}";
        resumeCommand = "${dpmsOn}";
      }
      # ~20 min after the screens go off
      {
        timeout = 1800;
        command = "${pkgs.systemd}/bin/systemctl suspend";
      }
    ];
    events = {
      # `loginctl lock-session` (control-center Lock button, swaync.nix)
      lock = "${lockCommand}";
      before-sleep = "${lockCommand}";
      after-resume = "${dpmsOn}";
    };
  };
}
