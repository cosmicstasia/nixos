# Agent harness configs and skills (chezmoi dot_agents, dot_claude/skills,
# dot_codex/skills, dot_pi/agent). Plain files, linked
# read-only. @HOME@ in a few skills is replaced with the real home.
#
# Not here on purpose (machine state, or secret):
#  - ~/.pi/agent/extensions/pi-omniroute-sync/settings.json (API key; `/omni setup` per machine)
{
  config,
  lib,
  pkgs,
  ...
}:
let
  home = config.home.homeDirectory;
  withHome =
    src:
    pkgs.runCommandLocal "agent-files" { } ''
      cp -r ${src} $out
      chmod -R u+w $out
      grep -rl '@HOME@' $out | while read -r f; do substituteInPlace "$f" --replace-quiet '@HOME@' '${home}'; done || true
    '';
in
{
  home.file = {
    ".agents/skills".source = withHome ./agents/skills;
    ".claude/skills".source = withHome ./claude/skills;
    ".codex/skills".source = withHome ./codex/skills;
    ".pi/agent/skills".source = withHome ./pi/agent/skills;
    ".pi/agent/extensions".source = ./pi/agent/extensions;
  };

  xdg.configFile."opencode/opencode.json".text = builtins.toJSON {
    "$schema" = "https://opencode.ai/config.json";
    mcp.servers.nixos = {
      type = "local";
      command = [
        "nix"
        "run"
        "github:utensils/mcp-nixos"
        "--"
      ];
    };
  };

  # pi rewrites settings.json (installs packages listed in it), so seed a
  # writable copy instead of a store link.
  home.activation.piSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ ! -e "${home}/.pi/agent/settings.json" ]; then
      run install -Dm644 ${./pi/agent/settings.json} "${home}/.pi/agent/settings.json"
    fi
  '';

  # A pre-Nix Claude Code install/updater left ~/.local/bin/claude pointing at
  # a dynamically linked binary under ~/.local/share/claude/versions. That
  # shadows the Nix wrapper and fails with "Could not start dynamically linked
  # executable" on NixOS, so remove only those self-update links.
  home.activation.cleanupClaudeSelfUpdate = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    link="${home}/.local/bin/claude"
    if [ -L "$link" ]; then
      case "$(readlink "$link")" in
        "${home}/.local/share/claude/versions/"*|../.local/share/claude/versions/*)
          rm -f "$link" ;;
      esac
    fi
  '';
}
