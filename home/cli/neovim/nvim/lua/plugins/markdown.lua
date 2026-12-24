-- Use the Nix-packaged markdown-preview.nvim (node-based, no downloaded ELF)
-- when home-manager provides NEOVIM_MARKDOWN_PREVIEW_DIR; otherwise fall back
-- to the normal lazy.nvim build.
local nix_dir = vim.env.NEOVIM_MARKDOWN_PREVIEW_DIR or ""

return {
  {
    "iamcco/markdown-preview.nvim",
    dir = nix_dir ~= "" and nix_dir or nil,
    build = nix_dir == "" and function()
      require("lazy").load({ plugins = { "markdown-preview.nvim" } })
      vim.fn["mkdp#util#install"]()
    end or false,
  },
}
