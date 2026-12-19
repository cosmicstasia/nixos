-- Was obsidian.lua.tmpl in chezmoi (vault path from a chezmoi prompt).
-- Now the vault comes from $OBSIDIAN_VAULT, set per host by home-manager
-- (dotfiles.obsidianVault); the plugin stays off when it is unset.
local vault = vim.env.OBSIDIAN_VAULT or ""

return {
  "obsidian-nvim/obsidian.nvim",
  enabled = vault ~= "",
  version = "*", -- use latest release, remove to use latest commit
  ---@module 'obsidian'
  ---@type obsidian.config
  opts = {
    legacy_commands = false, -- this will be removed in 4.0.0
    workspaces = {
      {
        name = "personal",
        path = vault,
      },
    },
  },
}
