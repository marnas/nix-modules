{ pkgs, ... }:
{
  # Agent multiplexer (tmux-style server + sidebar with per-agent state and
  # built-in git worktrees). Keys mirror the prefix-less tmux setup in
  # tmux.nix: Ctrl+h/j/k/l moves between panes, Alt drives everything else.
  programs.herdr = {
    enable = true;
    settings = {
      # config.toml is a read-only store link, so the first-run setup could
      # not save its answers anyway.
      onboarding = false;

      theme.name = "nord";

      keys = {
        prefix = "ctrl+b";

        focus_pane_left = "ctrl+h";
        focus_pane_down = "ctrl+j";
        focus_pane_up = "ctrl+k";
        focus_pane_right = "ctrl+l";

        # One workspace per repo/worktree, so the number row picks the
        # workspace (what tmux windows were used for); tabs get Alt+Shift.
        switch_workspace = "alt+1..9";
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
        ];
      };

      worktrees.directory = "~/workspace/.worktrees";

      ui = {
        agent_panel_sort = "priority";
        status_indicators = "symbols";
        show_agent_labels_on_pane_borders = true;
        prompt_new_tab_name = false;
        # In-app toasts only: desktop notifications already come from the
        # agents' own hooks.
        toast.delivery = "herdr";
        # Claude usage (5h block % + reset, weekly caps) and host, as in the
        # tmux status line. Herdr strips escape sequences and keeps the last
        # output line; see pkgs/claude-usage.
        tab_bar_right = [
          {
            type = "command";
            command = "${pkgs.claude-usage}/bin/claude-usage";
            interval_seconds = 15;
            timeout_seconds = 5;
          }
          { type = "hostname"; }
        ];
        tab_bar_right_separator = " · ";
      };

      session.resume_agents_on_restore = true;

      advanced.scrollback_limit_bytes = 50000000;
    };
  };
}
