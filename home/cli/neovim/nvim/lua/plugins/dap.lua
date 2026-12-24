local lldb_dap = require("config.executable").find("lldb-dap")

return {
  {
    "mfussenegger/nvim-dap",
    opts = function()
      if not lldb_dap then
        return
      end
      local dap = require("dap")
      -- LazyVim's clangd extra expects a "codelldb" adapter; point it at the
      -- Nix-provided lldb-dap instead of a downloaded/Mason binary.
      dap.adapters.codelldb = {
        type = "executable",
        command = lldb_dap,
        name = "lldb",
      }
      for _, lang in ipairs({ "c", "cpp" }) do
        if not dap.configurations[lang] or #dap.configurations[lang] == 0 then
          dap.configurations[lang] = {
            {
              type = "codelldb",
              request = "launch",
              name = "Launch file",
              program = function()
                return vim.fn.input("Path to executable: ", vim.fn.getcwd() .. "/", "file")
              end,
              cwd = "${workspaceFolder}",
              stopOnEntry = false,
            },
            {
              type = "codelldb",
              request = "attach",
              name = "Attach to process",
              pid = require("dap.utils").pick_process,
              cwd = "${workspaceFolder}",
            },
          }
        end
      end
    end,
  },
}
