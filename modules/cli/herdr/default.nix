{ pkgs, lib, ... }:
let
  # Fixed workspace numbers: Alt+N focuses slot N or creates it (tilish
  # behaviour), and the number shows in the sidebar. Herdr's own numbering is
  # positional and its switch_workspace binding only switches; see slots.sh.
  slots = pkgs.writeShellApplication {
    name = "herdr-slots";
    runtimeInputs = [
      pkgs.jq
      pkgs.python3
    ];
    text = builtins.readFile ./slots.sh;
  };

  # Ctrl+h/j/k/l as vim-tmux-navigator does in tmux.nix: move pane focus,
  # unless the pane runs Vim, which then gets the key for its own splits.
  navigate = pkgs.writeShellScript "herdr-navigate" ''
    herdr="''${HERDR_BIN_PATH:-herdr}"
    pane="$HERDR_ACTIVE_PANE_ID"
    if "$herdr" pane process-info --pane "$pane" \
      | ${lib.getExe pkgs.jq} -e '[.result.process_info.foreground_processes[] | .name, ((.argv[0] // "") | split("/") | last // "")] | any(test("^\\.?g?(view|n?vim?x?)(diff)?(-wrapped)?$"))' >/dev/null; then
      exec "$herdr" pane send-keys "$pane" "ctrl+$2"
    fi
    exec "$herdr" pane focus --pane "$pane" --direction "$1"
  '';
in
{
  # Agent multiplexer (tmux-style server + sidebar with per-agent state and
  # built-in git worktrees). Keys mirror the prefix-less tmux setup in
  # tmux.nix: Ctrl+h/j/k/l moves between panes, Alt drives everything else.
  programs.herdr = {
    enable = true;
    # Upstream draws every tab-bar status entry in one fixed colour and has no
    # left-hand slot. The patch makes status entries honour tmux-style
    # `#[fg=#rrggbb]`, `#[bold]` and `#[dim]` markup (which claude-usage
    # already emits for tmux) and draws a "herdr" label in the sidebar's
    # bottom-left corner, where tmux shows its session label. It also paints
    # the focused tab in minimal-tmux-status's blue (#698DDA): herdr has a
    # single accent for the focused tab and the active pane border, tmux uses
    # two colours. It costs a source build (Rust + Zig) on every herdr bump;
    # drop it once upstream grows styled status entries.
    #
    # Commented out while herdr is unused (the module is not imported, see
    # flake.nix). Without it the `#[...]` markup in tab_bar_right below is
    # drawn literally.
    # package = pkgs.herdr.overrideAttrs (old: {
    #   patches = (old.patches or [ ]) ++ [ ./tab-bar-markup.patch ];
    # });
    settings = {
      # config.toml is a read-only store link, so the first-run setup could
      # not save its answers anyway.
      onboarding = false;

      # Match the tmux look. nord's overlay0 (#4C566A) is tmux.nix's
      # pane-border-style already; the accent is its pane-active-border-style
      # (the focused tab gets its own colour from the patch above). tmux's
      # status line has no background of its own, so the bar and the inactive
      # tabs fall back to the terminal's.
      theme = {
        name = "nord";
        custom = {
          accent = "#BF616A";
          panel_bg = "reset";
          surface0 = "reset";
        };
      };

      keys = {
        prefix = "ctrl+b";

        # Pane focus is on Ctrl+h/j/k/l through the Vim-aware commands below;
        # herdr's own focus_pane_* keep their prefix+h/j/k/l defaults.

        # One workspace per repo/worktree, so the number row picks the
        # workspace (what tmux windows were used for, see the Alt+N commands
        # below); tabs get Alt+Shift.
        switch_tab = "alt+shift+1..9";

        split_vertical = "alt+enter";
        split_horizontal = "alt+minus";
        zoom = "alt+f";
        close_pane = "alt+shift+q";
        rename_workspace = "alt+r";
        detach = "alt+shift+e";
        reload_config = "alt+shift+c";

        new_worktree = "alt+g";
        open_worktree = "alt+o";
        goto = "alt+slash";
        # Jump between agents; with agent_panel_sort = "priority" the blocked
        # ones come first.
        next_agent = "alt+period";
        previous_agent = "alt+comma";

        copy_mode = "alt+space";
        swap_pane_left = "alt+shift+h";
        swap_pane_down = "alt+shift+j";
        swap_pane_up = "alt+shift+k";
        swap_pane_right = "alt+shift+l";

        resize_pane_left = "shift+left";
        resize_pane_down = "shift+down";
        resize_pane_up = "shift+up";
        resize_pane_right = "shift+right";

        command = [
          {
            # Claude Code task list in a temporary pane (tmux: prefix+T).
            key = "prefix+t";
            type = "pane";
            command = "${pkgs.claude-tasks}/bin/claude-tasks --follow";
            description = "claude task list";
          }
          {
            # Ctrl+l focuses the pane to the right, so Ctrl+p clears the
            # screen instead (same trade as in tmux.nix).
            key = "ctrl+p";
            type = "shell";
            command = ''"$HERDR_BIN_PATH" pane send-keys "$HERDR_ACTIVE_PANE_ID" ctrl+l'';
            description = "clear screen";
          }
        ]
        ++ map (n: {
          key = "alt+${toString n}";
          type = "shell";
          command = "${slots}/bin/herdr-slots go ${toString n}";
          description = "workspace ${toString n} (create if missing)";
        }) (lib.range 0 9)
        ++
          lib.mapAttrsToList
            (key: direction: {
              key = "ctrl+${key}";
              type = "shell";
              command = "${navigate} ${direction} ${key}";
              description = "focus pane ${direction} (Vim-aware)";
            })
            {
              h = "left";
              j = "down";
              k = "up";
              l = "right";
            };
      };

      worktrees.directory = "~/workspace/.worktrees";

      ui = {
        # tmux-style: status row at the bottom, plain splitters between panes
        # with no outer frame and no gaps.
        tab_bar_position = "bottom";
        pane_outer_borders = false;
        pane_gaps = false;
        pane_scrollbars = false;
        agent_panel_sort = "priority";
        status_indicators = "symbols";
        show_agent_labels_on_pane_borders = true;
        prompt_new_tab_name = false;
        # In-app toasts only: desktop notifications already come from the
        # agents' own hooks.
        toast.delivery = "herdr";
        # No "copied to clipboard" popup on every mouse selection.
        toast.clipboard.enabled = false;
        # Claude usage (5h block % + reset, weekly caps) and host, styled as in
        # the tmux status line (yellow base, severity colours and dimmed
        # countdowns from claude-usage's own markup, bold host). The markup
        # only renders with the patched package above.
        tab_bar_right = [
          {
            type = "command";
            command = ''printf '#[fg=#EBCB8B]%s' "$(${pkgs.claude-usage}/bin/claude-usage)"'';
            interval_seconds = 15;
            timeout_seconds = 5;
          }
          {
            type = "command";
            # Doubles as the periodic workspace-number sync (see slots.sh):
            # status commands are the only scheduler herdr offers.
            command = ''${slots}/bin/herdr-slots sync; printf '#[fg=default,bold]%s' "$(hostname -s)"'';
            interval_seconds = 10;
            timeout_seconds = 5;
          }
        ];
        # Workspace rows lead with their fixed number (the "$slot" token
        # published by herdr-slots).
        sidebar.spaces.rows = [
          [
            "state_icon"
            "$slot"
            "workspace"
          ]
          [
            "branch"
            "git_status"
          ]
        ];
        tab_bar_right_separator = " ";
      };

      session.resume_agents_on_restore = true;

      advanced.scrollback_limit_bytes = 50000000;
    };
  };
}
