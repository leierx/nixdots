local fzf_lua = require("fzf-lua")
local code_action = require("tiny-code-action")
local grep_defaults = require("fzf-lua.defaults").defaults.grep

-- lockfiles and agent docs drown out real matches; alt-l toggles them back in
local excluded_globs = {
  "AGENTS.md",
  "flake.lock",
  "nvim-pack-lock.json",
  "Cargo.lock",
  "package-lock.json",
  "pnpm-lock.yaml",
  "yarn.lock",
  "go.sum",
  "uv.lock",
  "poetry.lock",
}

local excluded_rg_opts = table.concat(
  vim.tbl_map(function(glob) return ("-g '!%s'"):format(glob) end, excluded_globs),
  " "
) .. " " .. grep_defaults.rg_opts

local function toggle_excluded(_, opts)
  local show = not opts._show_excluded
  local o = vim.tbl_deep_extend("keep", {
    resume = true,
    _show_excluded = show,
    rg_opts = show and grep_defaults.rg_opts or excluded_rg_opts,
  }, opts.__call_opts or {})
  -- live_grep_native leaves search="" in __call_opts, shadowing resumed query
  o.search = nil
  o.query = nil
  opts.__call_fn(o)
end

fzf_lua.setup({
  grep = {
    rg_opts = excluded_rg_opts,
    actions = {
      ["alt-l"] = {
        fn = toggle_excluded,
        reuse = true,
        header = function(o)
          return o._show_excluded and "hide lockfiles/AGENTS.md" or "include lockfiles/AGENTS.md"
        end,
      },
    },
  },
  fzf_opts = {
    ["--cycle"] = true,
  },
  keymap = {
    fzf = {
      true,
      ["ctrl-q"] = "select-all+accept",
    },
  },
})

code_action.setup({ picker = "fzf-lua" })
