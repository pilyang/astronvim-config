-- Python buffers get exactly one type checker: the one the project configures.
-- ty is the default; basedpyright only when the project root configures it and not ty.
local root_markers =
  { "ty.toml", "pyrightconfig.json", "pyproject.toml", "setup.py", "setup.cfg", "requirements.txt", "Pipfile", ".git" }

local function type_checker_root(server)
  return function(bufnr, on_dir)
    local root = vim.fs.root(bufnr, root_markers)
    local checker = "ty"
    if root and vim.fn.filereadable(root .. "/ty.toml") == 0 then
      local pyproject = vim.fn.filereadable(root .. "/pyproject.toml") == 1
          and "\n" .. table.concat(vim.fn.readfile(root .. "/pyproject.toml"), "\n")
        or ""
      if not pyproject:find "\n%[tool%.ty[%].]" then
        if
          vim.fn.filereadable(root .. "/pyrightconfig.json") == 1
          or pyproject:find "\n%[tool%.basedpyright[%].]"
          or pyproject:find "\n%[tool%.pyright[%].]"
        then
          checker = "basedpyright"
        end
      end
    end
    if checker == server then on_dir(root) end
  end
end

return {
  {
    "AstroNvim/astrolsp",
    optional = true,
    ---@type AstroLSPOpts
    opts = {
      ---@diagnostic disable: missing-fields
      config = {
        ty = {
          root_dir = type_checker_root "ty",
          -- prefer the project's pinned ty so editor diagnostics match its CLI,
          -- but only run a workspace binary from a root trusted via `vim.secure` (asks once per root)
          cmd = function(dispatchers, config)
            local ty = config.root_dir and config.root_dir .. "/.venv/bin/ty"
            if not ty or vim.fn.executable(ty) == 0 or not vim.secure.read(config.root_dir) then ty = "ty" end
            return vim.lsp.rpc.start({ ty, "server" }, dispatchers, { cwd = config.cmd_cwd, env = config.cmd_env })
          end,
        },
        basedpyright = {
          root_dir = type_checker_root "basedpyright",
          before_init = function(_, c)
            if not c.settings then c.settings = {} end
            if not c.settings.python then c.settings.python = {} end
            -- `python` does not exist on this machine (only `python3`), so
            -- exepath("python") returns "" and basedpyright gets no interpreter.
            -- Fall back to python3 / VIRTUAL_ENV so analysis actually resolves imports.
            local py = vim.fn.exepath "python"
            if py == "" then py = vim.fn.exepath "python3" end
            local venv = vim.env.VIRTUAL_ENV
            if venv and venv ~= "" then py = venv .. "/bin/python" end
            c.settings.python.pythonPath = py
          end,
          settings = {
            basedpyright = {
              analysis = {
                typeCheckingMode = "basic",
                autoImportCompletions = true,
                diagnosticSeverityOverrides = {
                  reportAttributeAccessIssue = "warning",
                  reportOptionalIterable = "warning",
                  reportReturnType = "warning",
                  reportUnusedImport = "information",
                  reportUnusedFunction = "information",
                  reportUnusedVariable = "information",
                  reportArgumentType = "none", -- NOTE: 함수인자로 | None optional 했을때 문제나는거 일단 무시
                  reportGeneralTypeIssues = "none",
                  reportOptionalMemberAccess = "none",
                  reportOptionalSubscript = "none",
                  reportPrivateImportUsage = "none",
                },
              },
            },
          },
        },
      },
    },
  },
  {
    -- AstroNvim v6: treesitter parsers are declared via AstroCore's `treesitter`
    -- module (nvim-treesitter moved to its `main` branch).
    "AstroNvim/astrocore",
    optional = true,
    ---@type AstroCoreOpts
    opts = {
      treesitter = {
        ensure_installed = { "python", "toml" },
      },
    },
  },
  {
    "mason-org/mason-lspconfig.nvim",
    optional = true,
    opts = function(_, opts)
      opts.ensure_installed = require("astrocore").list_insert_unique(opts.ensure_installed, { "ty", "basedpyright" })
    end,
  },
  {
    "jay-babu/mason-null-ls.nvim",
    optional = true,
    opts = function(_, opts)
      opts.ensure_installed = require("astrocore").list_insert_unique(opts.ensure_installed, { "black", "isort" }) -- NOTE: isort disabled
    end,
  },
  {
    "jay-babu/mason-nvim-dap.nvim",
    optional = true,
    opts = function(_, opts)
      opts.ensure_installed = require("astrocore").list_insert_unique(opts.ensure_installed, { "python" })
      if not opts.handlers then opts.handlers = {} end
      opts.handlers.python = function() end -- make sure python doesn't get set up by mason-nvim-dap, it's being set up by nvim-dap-python
    end,
  },
  {
    "WhoIsSethDaniel/mason-tool-installer.nvim",
    optional = true,
    opts = function(_, opts)
      opts.ensure_installed = require("astrocore").list_insert_unique(
        opts.ensure_installed,
        { "ty", "basedpyright", "black", "debugpy", "isort" }
      ) -- NOTE: isort disabled
    end,
  },
  {
    "linux-cultist/venv-selector.nvim",
    branch = "regexp",
    enabled = vim.fn.executable "fd" == 1 or vim.fn.executable "fdfind" == 1 or vim.fn.executable "fd-find" == 1,
    dependencies = {
      { "nvim-telescope/telescope.nvim", branch = "0.1.x", dependencies = { "nvim-lua/plenary.nvim" } },
      {
        "AstroNvim/astrocore",
        opts = {
          mappings = {
            n = {
              ["<Leader>lv"] = { "<Cmd>VenvSelect<CR>", desc = "Select VirtualEnv" },
            },
          },
        },
      },
    },
    opts = {},
    cmd = "VenvSelect",
  },
  {
    "mfussenegger/nvim-dap",
    optional = true,
    specs = {
      {
        "mfussenegger/nvim-dap-python",
        dependencies = "mfussenegger/nvim-dap",
        ft = "python", -- NOTE: ft: lazy-load on filetype
        config = function(_, opts)
          local path = vim.fn.exepath "python"
          local debugpy = require("mason-registry").get_package "debugpy"
          if debugpy:is_installed() then
            path = debugpy:get_install_path()
            if vim.fn.has "win32" == 1 then
              path = path .. "/venv/Scripts/python"
            else
              path = path .. "/venv/bin/python"
            end
          end
          require("dap-python").setup(path, opts)
        end,
      },
    },
  },
  {
    "nvim-neotest/neotest",
    optional = true,
    dependencies = { "nvim-neotest/neotest-python", config = function() end },
    opts = function(_, opts)
      if not opts.adapters then opts.adapters = {} end
      table.insert(opts.adapters, require "neotest-python"(require("astrocore").plugin_opts "neotest-python"))
    end,
  },
  {
    "stevearc/conform.nvim",
    optional = true,
    opts = {
      formatters_by_ft = {
        python = { "black", "isort" }, -- NOTE: isort disabled-- NOTE: isort disabled-- NOTE: isort disabled
      },
    },
  },
  {
    -- Jupytext support for Jupyter Notebooks
    "goerz/jupytext.nvim",
    version = "0.2.0",
    opts = {}, -- see Options
  },
}
