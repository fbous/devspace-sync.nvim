local config_mod = require("devspace-sync.config")
local sync = require("devspace-sync.sync")
local monitor = require("devspace-sync.monitor")

local M = {}

M.state = {
  config = nil,
  project_config = nil,
  targets = {},    -- name -> sync state
  initialized = false,
}

function M.setup(user_config)
  M.state.config = config_mod.apply(user_config)
  M.state.initialized = true

  if M.state.config.auto_start then
    M.try_auto_start()
  end
end

function M.try_auto_start()
  if not M.state.initialized then
    return
  end

  -- Stop any existing syncs
  M.stop_all()

  local cwd = vim.fn.getcwd()
  local project_config = config_mod.read_project_config(cwd)
  if not project_config then
    return
  end

  M.state.project_config = project_config
  M.start_from_config(project_config)
end

function M.start_from_config(project_config)
  if not project_config.targets then
    return
  end

  for target_name, _ in pairs(project_config.targets) do
    local preset = config_mod.get_preset(M.state.config, target_name)
    if preset then
      local state = M.get_or_create_state(target_name)
      sync.start(state, M.state.config, project_config)
    else
      vim.notify("devspace-sync: unknown preset '" .. target_name .. "', skipping", vim.log.levels.WARN)
    end
  end

  if M.state.config.monitor and next(M.state.targets) then
    monitor.start(
      M.state.targets,
      M.state.config,
      project_config,
      M.state.config.monitor.interval
    )
  end
end

function M.get_or_create_state(name)
  if not M.state.targets[name] then
    M.state.targets[name] = {
      name = name,
      job_id = nil,
      buf = nil,
      status = "stopped",
      start_time = nil,
      restart_count = 0,
    }
  end
  return M.state.targets[name]
end

function M.start(name)
  local project_config = M.state.project_config
  if not project_config then
    project_config = config_mod.read_project_config(vim.fn.getcwd())
  end
  if not project_config then
    vim.notify("devspace-sync: no project config found. Run :DevspaceSync to initialize.", vim.log.levels.WARN)
    return
  end
  M.state.project_config = project_config

  if name then
    local state = M.get_or_create_state(name)
    sync.start(state, M.state.config, project_config)
  else
    M.start_from_config(project_config)
  end
end

function M.stop(name)
  if name then
    local state = M.state.targets[name]
    if state then
      sync.stop(state)
    end
  else
    M.stop_all()
  end
end

function M.stop_all()
  monitor.stop()
  for _, state in pairs(M.state.targets) do
    sync.stop(state)
  end
  if sync.merged_buf and vim.api.nvim_buf_is_valid(sync.merged_buf) then
    vim.api.nvim_buf_delete(sync.merged_buf, { force = true })
  end
  sync.merged_buf = nil
  M.state.targets = {}
  M.state.project_config = nil
end

function M.restart(name)
  if not M.state.project_config then
    vim.notify("devspace-sync: no active sync session", vim.log.levels.WARN)
    return
  end

  if name then
    local state = M.state.targets[name]
    if state then
      sync.restart(state, M.state.config, M.state.project_config)
    end
  else
    for _, state in pairs(M.state.targets) do
      sync.restart(state, M.state.config, M.state.project_config)
    end
  end
end

function M.status()
  if not next(M.state.targets) then
    vim.notify("devspace-sync: no active targets", vim.log.levels.INFO)
    return
  end

  local lines = {}
  for name, state in pairs(M.state.targets) do
    local uptime = ""
    if state.start_time then
      local elapsed = math.floor((vim.uv.now() - state.start_time) / 1000)
      uptime = string.format(" (uptime: %ds)", elapsed)
    end
    local restarts = ""
    if state.restart_count > 0 then
      restarts = string.format(" [restarts: %d]", state.restart_count)
    end
    table.insert(lines, string.format("  %s: %s%s%s", name, state.status, uptime, restarts))
  end
  vim.notify("devspace-sync:\n" .. table.concat(lines, "\n"), vim.log.levels.INFO)
end

function M.log(name)
  if not next(M.state.targets) then
    vim.notify("devspace-sync: no active targets", vim.log.levels.WARN)
    return
  end

  if name then
    local state = M.state.targets[name]
    if not state then
      vim.notify("devspace-sync: unknown target '" .. name .. "'", vim.log.levels.ERROR)
      return
    end
    sync.show_log(state)
    return
  end

  -- Create merged buffer if it doesn't exist, populate with existing logs
  if not sync.merged_buf or not vim.api.nvim_buf_is_valid(sync.merged_buf) then
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_name(buf, "devspace-sync://all")
    vim.bo[buf].modifiable = false
    sync.merged_buf = buf

    -- Backfill with existing log content
    local all_lines = {}
    for target_name, state in pairs(M.state.targets) do
      if state.buf and vim.api.nvim_buf_is_valid(state.buf) then
        local lines = vim.api.nvim_buf_get_lines(state.buf, 0, -1, false)
        for _, line in ipairs(lines) do
          if line ~= "" then
            table.insert(all_lines, "[" .. target_name .. "] " .. line)
          end
        end
      end
    end
    if #all_lines > 0 then
      sync.append_lines(buf, all_lines)
    end
  end

  vim.cmd("botright split")
  vim.api.nvim_win_set_buf(vim.api.nvim_get_current_win(), sync.merged_buf)
  vim.cmd("normal! G")
end

function M.init()
  local config = M.state.config
  if not config then
    vim.notify("devspace-sync: plugin not configured. Call setup() first.", vim.log.levels.ERROR)
    return
  end

  local cwd = vim.fn.getcwd()

  -- Check if config already exists
  local existing = config_mod.read_project_config(cwd)
  if existing then
    vim.notify("devspace-sync: .devspace-sync.json found, starting sync.", vim.log.levels.INFO)
    M.state.project_config = existing
    M.start_from_config(existing)
    return
  end

  -- Build default config with inferred paths
  local project_config = { targets = {} }
  local lines = { "devspace-sync: creating project config with:" }

  for _, preset in ipairs(config.presets) do
    local remote_path = config_mod.infer_remote_path(config, preset, cwd)
    project_config.targets[preset.name] = { remote_path = remote_path }
    table.insert(lines, string.format("  %s -> %s:%s", preset.name, preset.pod, remote_path))
  end

  table.insert(lines, "")
  table.insert(lines, "(y)es start syncing / (e)dit config / (n)o cancel")

  vim.notify(table.concat(lines, "\n"), vim.log.levels.INFO)

  vim.ui.input({ prompt = "Confirm (y/e/n): " }, function(input)
    if not input then
      vim.notify("devspace-sync: cancelled.", vim.log.levels.INFO)
      return
    end
    local choice = input:lower()
    if choice == "y" or choice == "e" then
      if config_mod.write_project_config(cwd, project_config) then
        if choice == "y" then
          vim.notify("devspace-sync: config written, starting sync.", vim.log.levels.INFO)
          M.state.project_config = project_config
          M.start_from_config(project_config)
        else
          vim.notify("devspace-sync: config written.", vim.log.levels.INFO)
          vim.cmd("edit " .. vim.fn.fnameescape(cwd .. "/.devspace-sync.json"))
        end
      end
    else
      vim.notify("devspace-sync: cancelled.", vim.log.levels.INFO)
    end
  end)
end

function M.statusline()
  if not M.state.initialized or not next(M.state.targets) then
    return ""
  end

  local total = 0
  local ok = 0
  local syncing = 0
  local errors = 0
  local dead = 0

  for _, s in pairs(M.state.targets) do
    if s.status == "synced" then
      total = total + 1
      ok = ok + 1
    elseif s.status == "syncing" then
      total = total + 1
      syncing = syncing + 1
    elseif s.status == "error" then
      total = total + 1
      errors = errors + 1
    elseif s.status == "dead" then
      total = total + 1
      dead = dead + 1
    end
    -- "running" and "off" don't count toward total
  end

  if total == 0 then
    return ""
  end

  local hl, icon
  if dead > 0 or errors > 0 then
    hl = "DevspaceSyncError"
    icon = "✗"
  elseif syncing > 0 then
    hl = "DevspaceSyncWarn"
    icon = "⟳"
  elseif ok == total then
    hl = "DevspaceSyncOk"
    icon = "✓"
  else
    hl = "DevspaceSyncOk"
    icon = "✓"
  end

  return string.format("%%#%s#Sync:%d/%d %s%%#airline_x#", hl, ok, total, icon)
end

return M
