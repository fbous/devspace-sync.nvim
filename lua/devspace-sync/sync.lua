local config_mod = require("devspace-sync.config")

local M = {}

M.merged_buf = nil

-- Per-target state
-- {
--   name = "cluster-a",
--   job_id = nil,
--   buf = nil,
--   status = "off",  -- "off" | "running" | "syncing" | "synced" | "error" | "dead"
--   start_time = nil,
--   restart_count = 0,
-- }

function M.build_command(global_config, preset, remote_path, excludes)
  local cmd = {
    global_config.devspace_cmd, "sync",
    "--path", vim.fn.getcwd() .. ":" .. remote_path,
    "--pod", preset.pod,
  }

  if preset.kubeconfig then
    table.insert(cmd, "--kubeconfig")
    table.insert(cmd, preset.kubeconfig)
  end

  if preset.namespace then
    table.insert(cmd, "--namespace")
    table.insert(cmd, preset.namespace)
  end

  if preset.container then
    table.insert(cmd, "--container")
    table.insert(cmd, preset.container)
  end

  for _, pattern in ipairs(excludes) do
    table.insert(cmd, "--exclude")
    table.insert(cmd, pattern)
  end

  return cmd
end

local function strip_ansi(str)
  return (str:gsub("\27%[[%d;]*%a", ""))
end

function M.append_lines(buf, data)
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  local lines = {}
  for _, line in ipairs(data) do
    if line ~= "" then
      table.insert(lines, strip_ansi(line))
    end
  end
  if #lines == 0 then
    return
  end
  vim.bo[buf].modifiable = true
  -- If the buffer is empty (single blank line), replace it; otherwise append
  local count = vim.api.nvim_buf_line_count(buf)
  if count == 1 and vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == "" then
    vim.api.nvim_buf_set_lines(buf, 0, 1, false, lines)
  else
    vim.api.nvim_buf_set_lines(buf, -1, -1, false, lines)
  end
  vim.bo[buf].modifiable = false
end

local function parse_line(state, line)
  local clean = strip_ansi(line)
  if clean:find("^error ") or clean:find("^fatal ") or clean:find("Sync Error") or clean:find("Restarting because") then
    state.status = "error"
  elseif clean:find("Upload File") or clean:find("Retry upload") then
    state.status = "syncing"
  elseif clean:find("Successfully processed") or clean:find("Initial sync completed") then
    state.status = "synced"
  elseif clean:find("Start syncing") or clean:find("Sync started") then
    state.status = "running"
  end
end

function M.start(state, global_config, project_config)
  if state.job_id and vim.fn.jobwait({ state.job_id }, 0)[1] == -1 then
    return -- already running
  end

  local preset = config_mod.get_preset(global_config, state.name)
  if not preset then
    vim.notify("devspace-sync: unknown preset '" .. state.name .. "'", vim.log.levels.ERROR)
    return
  end

  local target_config = project_config.targets[state.name]
  if not target_config or not target_config.remote_path then
    vim.notify("devspace-sync: no remote_path for target '" .. state.name .. "'", vim.log.levels.ERROR)
    return
  end

  local excludes = config_mod.resolve_exclude(global_config, project_config, state.name)
  local cmd = M.build_command(global_config, preset, target_config.remote_path, excludes)

  -- Reuse existing buffer or create a new one
  local buf = state.buf
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    local existing = vim.fn.bufnr("devspace-sync://" .. state.name)
    if existing ~= -1 then
      buf = existing
    else
      buf = vim.api.nvim_create_buf(false, true)
      vim.api.nvim_buf_set_name(buf, "devspace-sync://" .. state.name)
      vim.bo[buf].modifiable = false
    end
  end

  -- Keep error status sticky until we see a success message
  if state.status ~= "error" then
    state.status = "running"
  end
  state.buf = buf

  local function on_output(_, data)
    vim.schedule(function()
      M.append_lines(state.buf, data)
      -- Also write to merged buffer with target prefix
      if M.merged_buf and vim.api.nvim_buf_is_valid(M.merged_buf) then
        local prefixed = {}
        for _, line in ipairs(data) do
          if line ~= "" then
            table.insert(prefixed, "[" .. state.name .. "] " .. strip_ansi(line))
          end
        end
        if #prefixed > 0 then
          M.append_lines(M.merged_buf, prefixed)
        end
      end
      for _, line in ipairs(data) do
        parse_line(state, line)
      end
    end)
  end

  local job_id = vim.fn.jobstart(cmd, {
    on_stdout = on_output,
    on_stderr = on_output,
    on_exit = function()
      vim.schedule(function()
        state.status = "dead"
        state.job_id = nil
      end)
    end,
  })

  state.job_id = job_id
  state.start_time = vim.uv.now()
end

function M.stop(state)
  if state.job_id then
    vim.fn.jobstop(state.job_id)
    state.job_id = nil
  end
  -- Keep the buffer for log history
  state.status = "off"
  state.restart_count = 0
end

function M.restart(state, global_config, project_config)
  M.stop(state)
  M.start(state, global_config, project_config)
end

function M.show_log(state)
  if not state.buf or not vim.api.nvim_buf_is_valid(state.buf) then
    vim.notify("devspace-sync: no log buffer for '" .. state.name .. "'", vim.log.levels.WARN)
    return
  end
  vim.cmd("botright split")
  vim.api.nvim_win_set_buf(vim.api.nvim_get_current_win(), state.buf)
  vim.cmd("normal! G")
end

function M.is_alive(state)
  if not state.job_id then
    return false
  end
  return vim.fn.jobwait({ state.job_id }, 0)[1] == -1
end

return M
