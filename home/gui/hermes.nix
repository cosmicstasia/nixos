# Hermes Agent + Desktop from the official flake (see the `hermes-agent`
# input in flake.nix). The upstream Home Manager module installs both the
# `hermes` CLI and the Electron desktop app, using the Nix-built agent runtime.
{ hermesAgent, lib, ... }:
{
  programs.hermes-agent = {
    enable = true;
    package = hermesAgent;
    desktop.enable = true;
  };

  # Keep the (disabled) user service on the same versioned package if it is
  # ever enabled.
  services.hermes-agent.package = hermesAgent;

  # The previous prebuilt AppImage created launcher symlinks into its
  # extracted Nix store path. Remove those stale links so the Nix profile
  # binaries are not shadowed on PATH.
  home.activation.cleanupLegacyHermesLinks = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    for name in hermes hermes-acp hermes-agent; do
      link="$HOME/.local/bin/$name"
      if [ -L "$link" ]; then
        case "$(readlink "$link")" in
          /nix/store/*-hermes-desktop-*-extracted/*) rm -f "$link" ;;
        esac
      fi
    done
  '';
}
