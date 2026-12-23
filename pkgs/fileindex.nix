# Safe-Rust home file indexer (names + text content) for the Quickshell
# launcher. Standard library only: no dependencies, no unsafe code.
{ lib, rustPlatform }:
rustPlatform.buildRustPackage {
  pname = "fileindex";
  version = "0.1.0";
  src = ./fileindex;
  cargoLock.lockFile = ./fileindex/Cargo.lock;
  doCheck = false;
  meta = {
    description = "File name and content indexer for the desktop launcher";
    license = lib.licenses.mit;
    mainProgram = "fileindex";
  };
}
