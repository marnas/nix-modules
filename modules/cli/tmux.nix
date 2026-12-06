{ pkgs, ... }:
let
  terminal = if pkgs.stdenv.hostPlatform.isDarwin then "xterm-256color" else "alacritty";
  # System-clipboard copy command for copy-mode yanks (absolute path so it
  # resolves inside tmux's copy-pipe shell regardless of PATH).
  clipCmd =
    if pkgs.stdenv.hostPlatform.isDarwin then "pbcopy" else "${pkgs.wl-clipboard}/bin/wl-copy";
  tuiApps = [
    "yazi"
    "lazygit"
    "btop"
    "htop"
    "ssh"
    "man"
  ];
  tuiAppsRegex = builtins.concatStringsSep "|" tuiApps;

  # Pieces of automatic-rename-format (see extraConfig). Each is evaluated for
  # one pane: the active one, or every pane in turn inside a #{P:...} loop.
  isClaude = "#{m/r:^\\.?claude(-wrapped)?$,#{pane_current_command}}";
  # Claude's session title arrives as the pane title behind a status glyph.
  claudeTitle = "#{s/^[^ ]+ //:pane_title}";
  # Non-empty when any pane of the window runs Claude.
  anyClaude = "#{P:#{?${isClaude},1,}}";
  # Title of the first Claude pane: the loop joins every match, the
  # substitution cuts at the first separator.
  firstClaudeTitle = "#{s/@@@.*//:#{P:#{?${isClaude},${claudeTitle}@@@,}}}";
in
{
  # One git worktree + one tmux window per task: `workmux add <branch>` (or
  # `-A` to name the branch from the prompt), `workmux merge` to land it and
  # clean up. The agent's hooks (wired where the agent is configured) report
  # its state, shown next to the window name.
  home.packages = [ pkgs.workmux ];
  xdg.configFile."workmux/config.yaml".source = (pkgs.formats.yaml { }).generate "workmux.yaml" {
    # Also answers the first-run prompt, which could not save its answer to
    # this read-only file.
    nerdfont = true;
    auto_update_check = false;
    agent = "claude";
    worktree_dir = "~/workspace/.worktrees/{project}";
    panes = [
      {
        command = "<agent>";
        focus = true;
      }
    ];
    # The window format is set with the status bar plugin below.
    status_format = false;
    status_icons = {
      working = "…";
      waiting = "?";
      done = "✓";
    };
  };

  programs.tmux = {
    enable = true;
    mouse = true;
    escapeTime = 10;
    baseIndex = 1;
    keyMode = "vi";
    sensibleOnTop = if pkgs.stdenv.hostPlatform.isDarwin then false else true;
    terminal = "tmux-256color";
    historyLimit = 100000;
    plugins = with pkgs; [
      {
        plugin = tilish-colemak;
        extraConfig = ''
          set -g @tilish-default 'main-vertical'
          set -g @tilish-colemak 'on'
          set -g @tilish-navigator 'on'
        '';
      }
      tmuxPlugins.better-mouse-mode
      tmuxPlugins.vim-tmux-navigator
      tmuxPlugins.nord
      # Status-right agent widgets: one dot per tmux session (yellow when an
      # agent there needs attention) and, for the current window, the agent
      # icon with a spinner while it runs. workmux (below) covers the
      # per-window state next to the window name; this is the cross-session
      # view. Fed by the agent's hooks calling the plugin's agent-state.sh.
      {
        plugin = tmux-agent-indicator;
        extraConfig = ''
          # No full-width status-bar flash on transitions; the pane border +
          # animated indicator is signal enough.
          set -g @agent-indicator-notification-enabled off
          # Spinner on the @agent_indicator token while an agent is running.
          set -g @agent-indicator-animation-enabled on

          # Status format MUST be set here, before agent-indicator loads, so its
          # token-substitution pass rewrites #{agent_*} into the script calls.
          # If set inside minimal-tmux-status's extraConfig it lands too late.
          # The #(...) usage widget (Claude 5h-block % + reset, per-model weekly
          # caps; shared across all panes) is left untouched by that pass and
          # evaluated by tmux itself on each status redraw — see pkgs/claude-usage.
          set -g @minimal-tmux-status-right '#{agent_session_dots} #{agent_indicator} #[fg=#EBCB8B]#(${pkgs.claude-usage}/bin/claude-usage)#[default] #[bold]#h  '
        '';
      }
      # Loaded after agent-indicator so token substitution has already happened.
      {
        plugin = tmuxPlugins.minimal-tmux-status;
        extraConfig = ''
          set -g @minimal-tmux-justify 'left'

          # The plugin's default window format plus the agent state workmux
          # keeps in @workmux_status (set by the agent's hooks). workmux would
          # inject this itself, per session, but status_format is off below so
          # the format lives here.
          set -g @minimal-tmux-window-status-format ' #I:#{?#{m:ssh*,#{pane_current_command}},#(ps -t #{pane_tty} -o args= | grep "^ssh " | sed "s/.* //"),#W}#{?@workmux_status, #{@workmux_status},} '
        '';
      }
      # Sessions, windows (with their names), layouts and working directories
      # survive a tmux or machine restart: prefix+Ctrl+s saves and
      # prefix+Ctrl+r restores by hand, continuum below does both unattended.
      {
        plugin = tmuxPlugins.resurrect;
        extraConfig = ''
          # A pane that ran Claude comes back with the most recent
          # conversation of its directory. Exact for one agent per worktree;
          # several sessions in one directory all resume the latest one. The
          # pattern stops at "claude" so claude-tasks and the like are left out.
          set -g @resurrect-processes '"~/bin/claude( |$)->claude --continue"'
        '';
      }
      # Must stay last: it saves from a hook appended to status-right, which a
      # plugin loaded later (the status bar above) would overwrite.
      {
        plugin = tmuxPlugins.continuum;
        extraConfig = ''
          set -g @continuum-restore 'on'
          set -g @continuum-save-interval '5'
        '';
      }
    ];
    extraConfig = ''
      bind -n S-Up resize-pane -U 5
      bind -n S-Down resize-pane -D 5
      bind -n S-Left resize-pane -L 5
      bind -n S-Right resize-pane -R 5

      # Prefix-less copy-mode (tilish is all Alt). vim-style visual selection:
      # M-Space to enter, v/V/C-v to select, motions to extend, y to yank
      # straight to the system clipboard and exit.
      bind -n M-Space copy-mode
      bind -T copy-mode-vi v   send -X begin-selection
      bind -T copy-mode-vi C-v send -X rectangle-toggle
      bind -T copy-mode-vi y   send -X copy-pipe-and-cancel "${clipCmd}"
      bind -T copy-mode-vi Y   send -X copy-line-and-cancel  "${clipCmd}"

      # Mouse drag-release: copy to clipboard without cancelling copy-mode. The
      # default MouseDragEnd1Pane binding is copy-pipe-and-cancel, and leaving
      # copy-mode snaps the view back to the live bottom — annoying when you've
      # scrolled up to grab text. copy-pipe keeps scroll position; q/Esc exits.
      bind -T copy-mode-vi MouseDragEnd1Pane send -X copy-pipe "${clipCmd}"

      # Mouse wheel over the status bar cycles windows by default (previous-
      # /next-window) — too easy to trigger by accident. Disable it.
      unbind -n WheelUpStatus
      unbind -n WheelDownStatus

      set-option -g focus-events on

      set-option -ga terminal-overrides ",${terminal}:Tc"

      # Window names: Claude's own session title when any pane of the window
      # runs Claude (the active pane's if it is one, else the first Claude
      # pane's, so the name holds while a shell pane next to it is active;
      # several sessions in one folder stay apart), otherwise the command for
      # the TUIs above, else the cwd basename (e.g. ".dotfiles"). allow-rename off keeps
      # programs from freezing the name with a rename escape. Windows made by
      # workmux carry an explicit name (the branch), which turns this off.
      # While the dashboard pane (Alt+w below) is the active one, the name
      # stays as it is.
      set -g allow-rename off
      set -g automatic-rename-format '#{?@workmux_dashboard,#{window_name},#{?${isClaude},#{=/24/…:${claudeTitle}},#{?#{!=:${anyClaude},},#{=/24/…:${firstClaudeTitle}},#{?#{m/r:^(${tuiAppsRegex})$,#{pane_current_command}},#{pane_current_command},#{b:pane_current_path}}}}}'

      # Pane borders: nord palette, heavy lines, bold red active border.
      set -g pane-border-style 'fg=#4C566A'
      set -g pane-active-border-style 'fg=#BF616A,bold'
      set -g pane-border-lines heavy
      set -g pane-border-indicators arrows

      # status-right is overridden by minimal-tmux-status via
      # @minimal-tmux-status-right (see plugin block below). Refresh it on an
      # interval so the embedded claude-usage widget (block % + reset, per-model weekly
      # countdown) updates; these redraws are also what triggers its
      # self-refresh of the usage cache. Minute-granularity data, 15s is ample.
      set -g status-interval 15

      # minimal-tmux-status never sets status-right-length, so tmux's default of
      # 40 applies — too short once the ~55-char usage widget renders, which
      # truncates the rightmost field (the hostname). Give it ample room for
      # agent dots + indicator + usage + host.
      set -g status-right-length 150

      # tmux 3.8 changed the default window-status-current-style from
      # "default" to "underscore", which underlines the active window name
      # under minimal-tmux-status's current-format. Pin the old default.
      set -g window-status-current-style default

      # prefix+T: Claude Code task list in a right side pane — every task, not
      # the five-row Ctrl+T view. Follows the most recently active session.
      bind T split-window -h -l 45 "${pkgs.claude-tasks}/bin/claude-tasks --follow"

      # Popups on the terminal's own background, as the panes are (tmux's
      # popup-style paints them grey), with the inactive pane border colour.
      set -g popup-style 'default'
      set -g popup-border-style 'fg=#4C566A'
      set -g popup-border-lines rounded

      # Alt+w (no prefix, next to tilish's Alt keys) toggles the workmux
      # dashboard: every agent across windows (state, worktree, session
      # title); Enter jumps to it, q or Alt+w closes. A modal floating pane
      # rather than a popup, because a popup takes every key and could not be
      # closed with the key that opened it. The pane option marks it.
      bind -n M-w if -F '#{@workmux_dashboard}' 'kill-pane' 'new-pane -O -x90% -y90% -X5% -Y5% -s bg=default -S fg=#4C566A -R fg=#4C566A "${pkgs.workmux}/bin/workmux dashboard" ; set -p @workmux_dashboard 1'

      # new shortcut to clean terminal
      bind -n C-p send-keys C-l
        
      # to forward Ctrl-Tab
      # set -g extended-keys on
    '';
  };
}
