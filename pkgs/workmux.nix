# workmux: git worktrees + tmux orchestration for coding agents. Not in
# nixpkgs, so it's built here from the published crate (crates.io tarball,
# which ships its Cargo.lock). Bump: change `version`, set both hashes to
# lib.fakeHash, build, and copy the hashes Nix reports.
{
  lib,
  rustPlatform,
  fetchCrate,
  git,
  tmux,
}:
rustPlatform.buildRustPackage (finalAttrs: {
  pname = "workmux";
  version = "0.1.285";

  src = fetchCrate {
    inherit (finalAttrs) pname version;
    hash = "sha256-Xy2cO0J1JEneze7HzcTucZ6Kp+5fKucgLYgkwZP6p1M=";
  };

  cargoHash = "sha256-AjOW5uU7cY1wbYMsNu8Hinhv4pl1fhiQvk96SfXGSIg=";

  # The test suite drives real git repos (and tmux).
  nativeCheckInputs = [
    git
    tmux
  ];
  preCheck = ''
    export HOME=$(mktemp -d)
    git config --global user.name nix
    git config --global user.email nix@localhost
    git config --global init.defaultBranch main
  '';

  meta = {
    description = "Opinionated workflow tool that orchestrates git worktrees and tmux";
    homepage = "https://github.com/raine/workmux";
    license = lib.licenses.mit;
    mainProgram = "workmux";
    platforms = lib.platforms.unix;
  };
})
