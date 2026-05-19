local M = {}

function M.check()
  vim.health.start("devspace-sync")

  local ds = require("devspace-sync")
  local config = ds.state.config

  if not config then
    vim.health.error("Plugin not configured", { "Call require('devspace-sync').setup({...})" })
    return
  end

  -- Check devspace binary
  if vim.fn.executable(config.devspace_cmd) == 1 then
    vim.health.ok("devspace binary found: " .. config.devspace_cmd)
  else
    vim.health.error("devspace binary not found: " .. config.devspace_cmd, {
      "Install devspace: brew install devspace",
    })
  end

  -- Check presets
  if #config.presets == 0 then
    vim.health.warn("No presets configured")
  else
    for _, preset in ipairs(config.presets) do
      local info = preset.name .. " (pod: " .. preset.pod .. ")"
      if preset.kubeconfig and vim.fn.filereadable(preset.kubeconfig) == 0 then
        vim.health.error("Kubeconfig not found for " .. info .. ": " .. preset.kubeconfig)
      else
        vim.health.ok("Preset: " .. info)
      end
    end
  end

  -- Check project config
  local project_config = require("devspace-sync.config").read_project_config(vim.fn.getcwd())
  if project_config then
    vim.health.ok("Project config found: .devspace-sync.json")
    for name, target in pairs(project_config.targets or {}) do
      vim.health.ok("  Target: " .. name .. " -> " .. target.remote_path)
    end
  else
    vim.health.info("No project config in current directory")
  end

  -- Check running syncs
  for name, state in pairs(ds.state.targets) do
    local msg = name .. ": " .. state.status
    if state.restart_count > 0 then
      msg = msg .. " (restarts: " .. state.restart_count .. ")"
    end
    if state.status == "syncing" then
      vim.health.ok(msg)
    elseif state.status == "error" then
      vim.health.warn(msg)
    elseif state.status == "stopped" then
      vim.health.info(msg)
    else
      vim.health.info(msg)
    end
  end
end

return M
