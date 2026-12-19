-- Added for dotfiles-nix: language servers, formatters and linters come from
-- Nix (programs.neovim.extraPackages), so Mason must not download its own
-- binaries (they are dynamically linked and break on NixOS anyway).
return {
  { "mason-org/mason.nvim", enabled = false },
  { "mason-org/mason-lspconfig.nvim", enabled = false },
  { "jay-babu/mason-nvim-dap.nvim", enabled = false },
}
