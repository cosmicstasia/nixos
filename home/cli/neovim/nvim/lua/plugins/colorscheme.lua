-- Colours follow the dotfiles theme engine. On her desktops home-manager
-- writes ~/.config/nvim/dotfiles-theme.lua (the active theme's base16
-- palette + a Nix-pinned mini.nvim), and mini.base16 paints with it. Where
-- that file doesn't exist (servers), her Catppuccin Mocha setup applies.
local file = vim.fn.stdpath("config") .. "/dotfiles-theme.lua"
local theme = vim.uv.fs_stat(file) and dofile(file) or nil

if theme then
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
