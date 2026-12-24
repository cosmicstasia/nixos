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
        bashls = { mason = false },
        yamlls = {
          mason = false,
          settings = {
            redhat = { telemetry = { enabled = false } },
            yaml = {
              keyOrdering = false,
              format = { enable = true },
              validate = true,
              schemaStore = { enable = true },
            },
          },
        },
      },
    },
  },
}
