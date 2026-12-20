-- Colours follow the dotfiles theme engine (theme.nix/theme.py).
-- ~/.config/nvim/dotfiles-theme.lua either contains the theme's dedicated
-- colorscheme plugin spec (Omarchy neovim.lua), or a base16 palette painted
-- with the Nix-pinned mini.nvim. Where that file doesn't exist (servers),
-- her Catppuccin Mocha setup applies.
local file = vim.fn.stdpath("config") .. "/dotfiles-theme.lua"
local theme = vim.uv.fs_stat(file) and dofile(file) or nil

if theme then
  if theme.mini then
    return {
      { dir = theme.mini, name = "mini.base16-dotfiles", lazy = false, priority = 1000 },
      {
        "LazyVim/LazyVim",
        opts = {
          colorscheme = function()
            require("mini.base16").setup({ palette = theme.palette })
            vim.g.colors_name = "dotfiles-" .. theme.name
          end,
        },
      },
    }
  end
  -- Dedicated colorscheme plugin spec from themes/omarchy/<name>/neovim.lua.
  return theme
end

return {
  {
    "catppuccin/nvim",
    name = "catppuccin",
    priority = 1000,
    opts = {
      flavour = "mocha",
      styles = {
        comments = { "italic" },
        conditionals = { "bold" },
        functions = { "bold" },
        keywords = { "bold" },
        loops = { "bold" },
        types = { "bold" },
      },
    },
  },
  {
    "LazyVim/LazyVim",
    opts = {
      colorscheme = "catppuccin-mocha",
    },
  },
}
