{
  config,
  pkgs,
  lib,
  ...
}:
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
  p = import ../desktop/palette.nix { inherit lib; };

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

  # Run at the end of the config. Restores once per server (a config reload
  # runs it again, hence the flag), and only into a server that started
  # within the last minute, once a client is attached and the server still
  # holds nothing but that client's own first pane (the state tmux-resurrect
  # treats as "from scratch": it replaces that pane instead of adding next
  # to it). A server nobody attaches to within ten seconds is left alone.
  resurrectRestoreOnce = pkgs.writeShellScript "tmux-restore-on-first-attach" ''
    tmux=${lib.getExe config.programs.tmux.package}
    [ -z "$("$tmux" show-options -gqv @restore-attempted)" ] || exit 0
    "$tmux" set-option -g @restore-attempted 1
    start="$("$tmux" display-message -p '#{start_time}')"
    now="$(${pkgs.coreutils}/bin/date +%s)"
    [ "$((now - start))" -le 60 ] || exit 0
    tries=0
    until [ -n "$("$tmux" list-clients 2>/dev/null)" ]; do
      tries=$((tries + 1))
      [ "$tries" -le 50 ] || exit 0
      ${pkgs.coreutils}/bin/sleep 0.2
    done
    panes="$("$tmux" list-panes -a | ${pkgs.coreutils}/bin/wc -l)"
    [ "$panes" -eq 1 ] || exit 0
    restore="$("$tmux" show-options -gqv @resurrect-restore-script-path)"
    if [ -x "$restore" ]; then
      exec "$restore"
    fi
  '';

  # ps for the save hook below, which walks a pane's process tree.
  psCmd = if pkgs.stdenv.hostPlatform.isDarwin then "/bin/ps" else "${pkgs.procps}/bin/ps";

  # tmux-resurrect post-save-layout hook, called with the state file it just
  # wrote. Field 11 of a "pane" line is ":<full command>"; for a pane running
  # Claude whose @claude_session_id is set it becomes
  # ":claude-resume <id>[ --permission-mode <mode>][ --model <model>]", so
  # the restore resumes that exact conversation rather than the latest one
  # in the directory. Those two are the only launch flags carried over: the
  # others (an initial prompt above all) must not be replayed.
  # tmux-resurrect records the command of the pane process's child. For an
  # agent started by workmux that is a login shell with Claude under it, so
  # such a pane is told by its current command (field 10) instead, and the
  # flags are read from the Claude process found in the pane's process tree.
  # Without a session id the line stays a shell.
  # A Claude pane in the `loop` session (the name Alt+l keys on) is the
  # loop agent instead: it becomes ":claude-loop-resume <id>", or
  # ":claude-loop-continue" without an id, and no flag is kept, since the
  # restore relaunches it from the current @loop-command (loopClaude).
  resurrectClaudeSessions = pkgs.writeShellScript "tmux-resurrect-claude-sessions" ''
    file="$1"
    [ -f "$file" ] || exit 0
    tmp="$(${pkgs.coreutils}/bin/mktemp)" || exit 0
    if ${pkgs.gawk}/bin/awk -F'\t' -v OFS='\t' -v tmux=${lib.getExe config.programs.tmux.package} -v ps=${psCmd} '
      # The process table, read once: children and command line per pid.
      function loadprocs(   cmd, line, f) {
        if (loaded++) return
        cmd = ps " -A -ww -o pid=,ppid=,args= 2>/dev/null"
        while ((cmd | getline line) > 0) {
          sub(/^ +/, "", line)
          if (split(line, f, " ") < 3 || f[1] !~ /^[0-9]+$/ || f[2] !~ /^[0-9]+$/) continue
          kids[f[2]] = kids[f[2]] " " f[1]
          sub(/^[0-9]+ +[0-9]+ +/, "", line)
          args[f[1]] = line
        }
        close(cmd)
      }
      # Pid of the Claude process nearest to the pane process `root` in its
      # process tree (breadth first: Claude has children of its own), or "".
      function claudepid(root,   queue, head, tail, pid, n, k, i) {
        if (root !~ /^[0-9]+$/) return ""
        loadprocs()
        queue[0] = root; head = 0; tail = 1
        while (head < tail) {
          pid = queue[head++]
          if (args[pid] ~ /^([^ ]*\/)?\.?claude(-wrapped)?( |$)/) return pid
          n = split(kids[pid], k, " ")
          for (i = 1; i <= n; i++) queue[tail++] = k[i]
        }
        return ""
      }
      # Value of launch flag `name` of process `pid`, or "". Read from its
      # argument vector, so a prompt that mentions the flag is not taken for
      # it; nothing after "--" (where workmux puts the prompt) is looked at.
      # Without /proc the space-joined command line has to do; the first
      # occurrence counts, since flags come before a prompt.
      function flag(pid, name,   file, save, a, n, argv, text, i) {
        if (pid == "") return ""
        file = "/proc/" pid "/cmdline"
        n = 0; save = RS; RS = "\0"
        while ((getline a < file) > 0) argv[++n] = a
        close(file); RS = save
        if (n == 0) {
          text = args[pid]
          sub(/ -- .*/, "", text)
          n = split(text, argv, " ")
        }
        for (i = 2; i <= n; i++) {
          if (argv[i] == "--") break
          if (argv[i] == name && i < n) return argv[i + 1]
          if (index(argv[i], name "=") == 1) return substr(argv[i], length(name) + 2)
        }
        return ""
      }
      # A pane running Claude: as the child of the pane shell (started by
      # hand, or restored), or, outside the loop session, further down the
      # process tree, which field 10 (the current command) tells. A line
      # this hook has already rewritten is not one of those.
      $1 == "pane" && ($11 ~ /\/bin\/claude( |$)/ || ($2 != "loop" && $10 ~ /^\.?claude(-wrapped)?$/ && $11 !~ /^:claude-(resume|loop-resume|loop-continue)( |$)/)) {
        direct = ($11 ~ /\/bin\/claude( |$)/)
        target = $2 ":" $3 "." $6
        id = ""
        panepid = ""
        # The target goes through a shell: skip a session name that could
        # be read as anything but a name.
        if (target ~ /^[-A-Za-z0-9_.:@+ ]+$/) {
          cmd = tmux " show-options -pqv -t \"" target "\" @claude_session_id 2>/dev/null"
          cmd | getline id
          close(cmd)
          cmd = tmux " display-message -p -t \"" target "\" \"#{pane_pid}\" 2>/dev/null"
          cmd | getline panepid
          close(cmd)
        }
        if (id !~ /^[0-9a-f-]+$/) id = ""
        if ($2 == "loop") {
          $11 = (id != "") ? ":claude-loop-resume " id : ":claude-loop-continue"
        } else if (id != "") {
          pid = claudepid(panepid)
          mode = ""
          if (direct) {
            if (match($11, /--permission-mode[ =][A-Za-z]+/)) {
              mode = " " substr($11, RSTART, RLENGTH)
              sub(/=/, " ", mode)
            }
          } else {
            mode = flag(pid, "--permission-mode")
            mode = (mode ~ /^[A-Za-z]+$/) ? " --permission-mode " mode : ""
          }
          # The value is typed into the pane shell and passes through a sed
          # replacement on the way: nothing but a plain model name, quoted
          # when it carries a suffix in brackets ("opus[1m]").
          model = flag(pid, "--model")
          if (model !~ /^[][A-Za-z0-9._-]+$/) model = ""
          else if (model ~ /[][]/) model = " --model \047" model "\047"
          else model = " --model " model
          $11 = ":claude-resume " id mode model
        }
      }
      { print }
    ' "$file" > "$tmp"; then
      ${pkgs.coreutils}/bin/cat "$tmp" > "$file"
    fi
    ${pkgs.coreutils}/bin/rm -f "$tmp"
  '';

  # Restore command of the loop pane, called with the Claude flags that pick
  # the conversation (--resume <id> or --continue). Runs @loop-command as it
  # is set now, not as it was when saved (its store paths change with every
  # generation), through default-shell as Alt+l's new-session does; with the
  # option unset, plain `claude`. The inner exec matters: fish -c stays as
  # the parent of its command, and the next save, which reads the pane
  # shell's child, would then see "fish -c claude ..." and not match it.
  loopClaude = pkgs.writeShellScript "tmux-loop-claude" ''
    tmux=${lib.getExe config.programs.tmux.package}
    cmd="$("$tmux" show-options -gqv @loop-command)"
    [ -n "$cmd" ] || exec claude "$@"
    shell="$("$tmux" show-options -gqv default-shell)"
    exec "''${shell:-${pkgs.bash}/bin/sh}" -c "exec $cmd $*"
  '';

  # Alt+h (below), called with the current session's name, the window to
  # move, the session's window count and the client. Outside `hold` the
  # window goes to `hold`; inside it, back to the most recently attached
  # session that is neither `loop` nor `hold`. A missing destination is
  # created detached, and the moved window replaces (-k) the shell window
  # that comes with it. The client stays where it is, unless this was its
  # session's last window: the session ends with it, so the client follows
  # the window rather than being detached.
  holdToggle = pkgs.writeShellScript "tmux-hold-toggle" ''
    set -eu
    tmux=${lib.getExe config.programs.tmux.package}
    session="$1" window="$2" windows="$3" client="$4"
    if [ "$session" = hold ]; then
      dest="$("$tmux" list-sessions \
        -f '#{&&:#{!=:#{session_name},loop},#{!=:#{session_name},hold}}' \
        -F '#{session_last_attached} #{session_id}' |
        ${pkgs.coreutils}/bin/sort -rn | ${pkgs.coreutils}/bin/head -n 1 |
        ${pkgs.coreutils}/bin/cut -d ' ' -f 2)"
      new=()
    else
      dest="$("$tmux" list-sessions -f '#{==:#{session_name},hold}' -F '#{session_id}')"
      new=(-s hold)
    fi
    if [ -z "$dest" ]; then
      read -r dest placeholder < <("$tmux" new-session -d "''${new[@]}" -P -F '#{session_id} #{window_id}')
      to=(-k -t "$placeholder")
    else
      to=(-t "$dest:")
    fi
    if [ "$windows" -le 1 ]; then
      "$tmux" switch-client -c "$client" -t "$dest"
      "$tmux" move-window -s "$window" "''${to[@]}"
    else
      "$tmux" move-window -d -s "$window" "''${to[@]}"
    fi
  '';

  # Status bar pieces shared by the label and the window list. Styles inside
  # a #{?...} branch are space-separated: a comma would end the branch.
  inLoop = "#{==:#{session_name},loop}";
  accent = "#{?${inLoop},#[bg=${p.hex p.accent} fg=#000000],#[bg=${p.hex p.info} fg=#000000]}";
  # minimal-tmux-status's default window format plus the agent state workmux
  # keeps in @workmux_status.
  windowFormat = " #I:#{?#{m:ssh*,#{pane_current_command}},#(ps -t #{pane_tty} -o args= | grep \"^ssh \" | sed \"s/.* //\"),#W}#{?@workmux_status, #{@workmux_status},} ";
in
{
  # One git worktree + one tmux window per task: `workmux add <branch>` (or
  # `-A` to name the branch from the prompt), `workmux merge` to land it and
  # clean up. The agent's hooks (wired where the agent is configured) report
  # its state, shown next to the window name.
  home.packages = [ pkgs.workmux ];

  # A home-manager switch only replaces tmux.conf; a running server keeps the
  # old settings until it re-reads the file. Do that on activation, whenever
  # the generated config changed and a server is up. With secureSocket the
  # socket lives under XDG_RUNTIME_DIR, which the activation environment may
  # not have exported.
  xdg.configFile."tmux/tmux.conf".onChange = ''
    ${lib.optionalString config.programs.tmux.secureSocket ''
      export TMUX_TMPDIR="''${TMUX_TMPDIR:-''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}}"
    ''}
    tmux=${lib.getExe config.programs.tmux.package}
    if "$tmux" list-sessions >/dev/null 2>&1; then
      "$tmux" source-file ${config.xdg.configHome}/tmux/tmux.conf || true
    fi
  '';
  xdg.configFile."workmux/config.yaml".source = (pkgs.formats.yaml { }).generate "workmux.yaml" {
    # Also answers the first-run prompt, which could not save its answer to
    # this read-only file.
    nerdfont = true;
    auto_update_check = false;
    agent = "claude";
    # Per-task model choice: `workmux add <branch> -a opus`. Plain `claude`
    # (the default above) keeps whatever model the Claude settings select.
    agents = lib.genAttrs [ "fable" "opus" "sonnet" "haiku" ] (model: {
      type = "claude";
      command = "claude";
      args = [
        "--model"
        model
      ];
    });
    worktree_dir = "~/workspace/.worktrees/{project}";
    panes = [
      {
        command = "<agent>";
        focus = true;
      }
    ];
    # Dashboard (Alt+w): agents that just reported back at the top, the ones
    # sitting longest at the bottom. Only the default: `s` in the dashboard
    # cycles the mode and that choice is remembered over this one.
    dashboard.sort_mode = "recency";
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
          # The widget rests in the palette's muted grey, pushed as the default
          # so the formatter's `fg=default` comes back to it after a segment it
          # coloured: yellow and red are kept for a limit that needs attention.
          set -g @minimal-tmux-status-right '#{agent_session_dots} #{agent_indicator} #[fg=${p.hex p.muted}]#[push-default]#(${pkgs.claude-usage}/bin/claude-usage)#[pop-default]#[default] #[bold]#h  '
        '';
      }
      # Loaded after agent-indicator so token substitution has already happened.
      {
        plugin = tmuxPlugins.minimal-tmux-status;
        extraConfig = ''
          set -g @minimal-tmux-justify 'left'

          # The plugin's left label, highlighted in the session's accent while
          # the prefix is held. It reads "tmux" in every session: in the loop
          # session (Alt+l below) the yellow window tab already says "loop".
          set -g @minimal-tmux-status-left '#{?client_prefix,${accent},#[bg=default fg=default]}#[bold] tmux #[bg=default,fg=default,bold]'

          # The plugin's default window format plus the agent state workmux
          # keeps in @workmux_status (set by the agent's hooks). workmux would
          # inject this itself, per session, but status_format is off below so
          # the format lives here.
          set -g @minimal-tmux-window-status-format '${windowFormat}'
        '';
      }
      # Sessions, windows (with their names), layouts and working directories
      # survive a tmux or machine restart: prefix+Ctrl+s saves and
      # prefix+Ctrl+r restores by hand, continuum below does both unattended.
      {
        plugin = tmuxPlugins.resurrect;
        extraConfig = ''
          # A pane that ran Claude comes back with its own conversation. The
          # save hook below rewrites the saved command of every Claude pane
          # that carries @claude_session_id (set by the agent's SessionStart
          # hook, wired where the agent is configured) to
          # "claude-resume <id>", which the first entry turns back into
          # `claude --resume <id>`, with the permission mode and model it was
          # started with. That covers an agent workmux started under a
          # login shell too. A Claude pane without the option falls to
          # the last entry: the most recent conversation of its directory,
          # which is only right for one session per directory. That pattern
          # stops at "claude" so claude-tasks and the like are left out.
          # The loop pane (session `loop`) is saved as
          # "claude-loop-resume <id>" or "claude-loop-continue" and the two
          # middle entries run loopClaude: the current @loop-command (plain
          # `claude` when unset) plus `--resume <id>` or `--continue`.
          # tmux-resurrect joins the commands of every entry that matches,
          # not just the first, so no pattern may match another's marker.
          set -g @resurrect-processes '"~claude-resume->claude --resume *" "~claude-loop-resume->${loopClaude} --resume *" "~claude-loop-continue->${loopClaude} --continue" "~/bin/claude( |$)->claude --continue"'
          set -g @resurrect-hook-post-save-layout '${resurrectClaudeSessions}'
        '';
      }
      # Must stay last: it saves from a hook appended to status-right, which a
      # plugin loaded later (the status bar above) would overwrite.
      {
        plugin = tmuxPlugins.continuum;
        extraConfig = ''
          # Saving only. continuum's own restore-on-start runs one second
          # into the config load, which is before the first client's session
          # exists: the saved sessions are created first and the client then
          # lands in a new, empty one. The restore is started from the first
          # attach instead (below).
          set -g @continuum-restore 'off'
          set -g @continuum-save-interval '5'
        '';
      }
    ];
    extraConfig = ''
      # Restore the saved sessions once the first client has attached to a
      # server that has just started. By then the client's own session exists,
      # so tmux-resurrect restores into it and switches the client to the
      # session it was in at the last save. Started from here rather than from
      # a client-attached hook, which never ran for the client whose `tmux`
      # started the server when tried; the script waits for that client itself.
      run-shell -b "${resurrectRestoreOnce}"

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

      # Pane borders: thin grey hairlines from the desktop palette, the
      # active pane a step lighter (the desktop marks focus the same way).
      set -g pane-border-style 'fg=${p.hex p.line}'
      set -g pane-active-border-style 'fg=${p.hex p.muted}'
      set -g pane-border-lines single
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

      # One accent per session, as an editor's statusline changes colour with
      # the mode: the current window is yellow in the loop session and the
      # plugin's blue everywhere else. Replaces the plugin's own
      # current-window format, which takes a single fixed colour.
      set -g window-status-current-format '${accent}${windowFormat}#{?window_zoomed_flag,󰊓 ,}#[fg=default bg=default]'

      # prefix+T: Claude Code task list in a right side pane — every task, not
      # the five-row Ctrl+T view. Follows the most recently active session.
      bind T split-window -h -l 45 "${pkgs.claude-tasks}/bin/claude-tasks --follow"

      # Popups on the terminal's own background, as the panes are (tmux's
      # popup-style paints them grey), with the inactive pane border colour.
      set -g popup-style 'default'
      set -g popup-border-style 'fg=${p.hex p.line}'
      set -g popup-border-lines rounded

      # Prompts and messages (new session, rename, errors) on the palette's
      # raised grey, as the desktop's panels are. The nord plugin above sets
      # them to cyan on bright black.
      set -g message-style 'bg=${p.hex p.raised} fg=${p.hex p.strong}'
      set -g message-command-style 'bg=${p.hex p.raised} fg=${p.hex p.strong}'

      # Alt+w (no prefix, next to tilish's Alt keys) toggles the workmux
      # dashboard: every agent across windows (state, worktree, session
      # title); Enter jumps to it, q or Alt+w closes. A modal floating pane
      # rather than a popup, because a popup takes every key and could not be
      # closed with the key that opened it. The pane option marks it.
      bind -n M-w if -F '#{@workmux_dashboard}' 'kill-pane' 'new-pane -O -x90% -y90% -X5% -Y5% -s bg=default -S fg=${p.hex p.line} -R fg=${p.hex p.line} "${pkgs.workmux}/bin/workmux dashboard" ; set -p @workmux_dashboard 1'

      # Alt+l toggles the "loop" session: one long-lived front-desk agent in
      # ~/workspace that takes requests and commissions workmux worktrees,
      # kept apart from the sessions whose windows hold the workers. From
      # anywhere it switches to `loop` (created on first use, running
      # @loop-command if set, else a shell); inside `loop` it goes back to the
      # session it was called from. The window is named explicitly: its
      # command runs under the shell (`fish -c ...`), which is what tmux
      # reports as the pane's command, so the Claude-title rename never sees
      # a Claude pane there and would fall back to the directory name.
      bind -n M-l if -F '#{==:#{session_name},loop}' 'switch-client -l' 'run-shell "tmux has-session -t =loop 2>/dev/null || tmux new-session -d -s loop -n loop -c ~/workspace #{q:@loop-command}; tmux switch-client -t =loop"'

      # Alt+h parks the current window in the "hold" session, for workers
      # waiting on someone else (a review, a rollout), so the session being
      # worked in keeps only the ones being driven; inside `hold` it sends
      # the window back to the most recently attached session other than
      # `loop`. `hold` is created on first use and disappears with its last
      # window; workmux follows the agent's pane wherever it goes. Does
      # nothing in `loop`, whose window is never parked. See holdToggle.
      bind -n M-h if -F '#{!=:#{session_name},loop}' 'run-shell "${holdToggle} #{q:session_name} #{window_id} #{session_windows} #{q:client_name}"'

      # Escape closes a prompt (new session, rename window). keyMode = "vi"
      # also puts the prompt line in vi mode, where Escape only leaves insert
      # mode and the prompt stays open; copy-mode keeps its vi keys.
      set -g status-keys emacs

      # Sessions without the prefix, next to tilish's Alt keys: Alt+s toggles
      # the session picker (what prefix+s does: arrows or j/k, Enter to switch,
      # x to kill one; while it is open the key sends q to close it), Alt+a
      # asks for a name and creates a session in the current pane's directory,
      # or switches to it if the name exists.
      bind -n M-s if -F '#{==:#{pane_mode},tree-mode}' 'send-keys q' 'choose-tree -Zs'
      bind -n M-a command-prompt -p "New session:" "new-session -A -s '%%' -c '#{pane_current_path}'"

      # Alt+s was tilish's main-horizontal layout; Alt+v now toggles between
      # main-vertical (the default) and main-horizontal instead. The window
      # option remembers which one is on, since tmux does not expose the
      # layout's name. Declared after the plugins, so these replace tilish's.
      bind -n M-v if -F '#{==:#{@main-layout},main-horizontal}' 'select-layout main-vertical ; select-layout -E ; set -w @main-layout main-vertical' 'select-layout main-horizontal ; select-layout -E ; set -w @main-layout main-horizontal'

      # new shortcut to clean terminal
      bind -n C-p send-keys C-l
        
      # to forward Ctrl-Tab
      # set -g extended-keys on
    '';
  };
}
