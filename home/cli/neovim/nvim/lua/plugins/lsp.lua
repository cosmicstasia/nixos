return {
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        nil_ls = {
          mason = false, -- don't try to install nil via Mason
          settings = {
            ["nil"] = {
              formatting = {
                command = { "nixfmt" },
              },
              nix = {
                flake = {
                  -- Fetch/archive missing flake inputs automatically and evaluate
                  -- all inputs so completion covers attributes across them.
                  autoArchive = true,
                  autoEvalInputs = true,
                  nixpkgsInputName = "nixpkgs",
                },
              },
            },
          },
        },
        ty = {},
      },
    },
  },
}
