if vim.g.loaded_devspace_sync then
  return
end
vim.g.loaded_devspace_sync = true

local subcommands = { "start", "stop", "restart", "status", "log" }

vim.api.nvim_create_user_command("DevspaceSync", function(opts)
  local ds = require("devspace-sync")
  local args = vim.split(opts.args, "%s+", { trimempty = true })
  local subcmd = args[1]
  local name = args[2]

  if not subcmd then
    ds.init()
  elseif subcmd == "start" then
    ds.start(name)
  elseif subcmd == "stop" then
    ds.stop(name)
  elseif subcmd == "restart" then
    ds.restart(name)
  elseif subcmd == "status" then
    ds.status()
  elseif subcmd == "log" then
    ds.log(name)
  else
    vim.notify("devspace-sync: unknown subcommand '" .. subcmd .. "'", vim.log.levels.ERROR)
  end
end, {
  nargs = "*",
  complete = function(_, cmdline)
    local args = vim.split(cmdline, "%s+", { trimempty = true })
    if #args <= 2 then
      local prefix = args[2] or ""
      return vim.tbl_filter(function(s)
        return s:find(prefix, 1, true) == 1
      end, subcommands)
    elseif #args == 3 then
      local ds = require("devspace-sync")
      local names = {}
      for n in pairs(ds.state.targets) do
        table.insert(names, n)
      end
      return names
    end
    return {}
  end,
})

local group = vim.api.nvim_create_augroup("DevspaceSync", { clear = true })

vim.api.nvim_create_autocmd("VimEnter", {
  group = group,
  callback = function()
    local ds = require("devspace-sync")
    if ds.state.initialized then
      ds.try_auto_start()
    end
  end,
})

vim.api.nvim_create_autocmd("DirChanged", {
  group = group,
  callback = function()
    local ds = require("devspace-sync")
    if ds.state.initialized and ds.state.config.auto_start then
      ds.try_auto_start()
    end
  end,
})

vim.api.nvim_create_autocmd("VimLeave", {
  group = group,
  callback = function()
    local ds = require("devspace-sync")
    ds.stop_all()
  end,
})

-- Global statusline function
function DevspaceSyncStatusLine()
  return require("devspace-sync").statusline()
end
