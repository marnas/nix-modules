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
    # bottom-left corner, where tmux shows its session label. It
    # costs a source build (Rust + Zig) on every herdr bump; drop it once
    # upstream grows styled status entries.
    package = pkgs.herdr.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [ ./tab-bar-markup.patch ];
    });
    settings = {
      # config.toml is a read-only store link, so the first-run setup could
      # not save its answers anyway.
      onboarding = false;

      # Match the tmux look. tmux's status line and panes use the terminal's
      # own colours, so start from the "terminal" theme (host ANSI palette and
      # background) rather than nord, whose surfaces are blue-grey. The accent
      # (active tab, active borders) is minimal-tmux-status's active-window
      # blue; the greys replace ANSI bright-black, which is too light for row
      # backgrounds and separators.
      theme = {
        name = "terminal";
        custom = {
          accent = "#698DDA";
          active_row_bg = "#2a2a2a";
          surface1 = "#3a3a3a";
          surface_dim = "#3a3a3a";
          overlay0 = "#6b6b6b";
        };
      };

      keys = {
        prefix = "ctrl+b";

        focus_pane_left = "ctrl+h";
        focus_pane_down = "ctrl+j";
        focus_pane_up = "ctrl+k";
        focus_pane_right = "ctrl+l";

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
        }) (lib.range 0 9);
      };

      worktrees.directory = "~/workspace/.worktrees";

      ui = {
        accent = "#698DDA";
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
            command = ''${slots}/bin/herdr-slots sync; printf '#[fg=#D8DEE9,bold]%s' "$(hostname -s)"'';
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
