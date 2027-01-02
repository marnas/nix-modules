{
  tmuxPlugins,
  fetchFromGitHub,
  lib,
}:
let
  p = import ../../modules/desktop/palette.nix { inherit lib; };
in
tmuxPlugins.mkTmuxPlugin {
  pluginName = "agent-indicator";
  # mkTmuxPlugin's default rtpFilePath converts hyphens in pluginName to
  # underscores; upstream ships agent-indicator.tmux so we set this explicitly.
  rtpFilePath = "agent-indicator.tmux";
  version = "unstable-2025-11-30";
  src = fetchFromGitHub {
    owner = "accessd";
    repo = "tmux-agent-indicator";
    rev = "566dda63be1f38efe40528c90c6076a589051df8";
    hash = "sha256-l5ceGR7JVKuiaGobPQyhON0jOjITf77zdWhs/sjk/uw=";
  };

  # The running animation (a scanner on the status line) is drawn in three
  # fixed reds upstream, with no option for them. Here it takes the desktop
  # palette: the head in the "ok" green that marks a running agent everywhere
  # else, its trail in the dim grey, the rail in the hairline grey.
  postPatch = ''
    substituteInPlace scripts/indicator.sh \
      --replace-fail 'local bright="colour196"' 'local bright="${p.hex p.ok}"' \
      --replace-fail 'local trail="colour160"' 'local trail="${p.hex p.dim}"' \
      --replace-fail 'local dim="colour52"' 'local dim="${p.hex p.line}"'
  '';

  meta = with lib; {
    homepage = "https://github.com/accessd/tmux-agent-indicator";
    description = "Visual feedback for AI agent states (running / needs-input / done) in tmux";
    license = licenses.mit;
    platforms = platforms.unix;
  };
}
