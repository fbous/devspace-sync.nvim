local sync = require("devspace-sync.sync")

local M = {}

M.timer = nil

function M.start(states, global_config, project_config, interval)
  if M.timer then
    M.stop()
  end

  M.timer = vim.uv.new_timer()
  M.timer:start(interval, interval, vim.schedule_wrap(function()
    for _, state in pairs(states) do
      if state.status ~= "off" and not sync.is_alive(state) then
        state.restart_count = state.restart_count + 1
        vim.notify(
          "devspace-sync: restarting '" .. state.name .. "' (attempt " .. state.restart_count .. ")",
          vim.log.levels.WARN
        )
        sync.start(state, global_config, project_config)
      end
    end
  end))
end

function M.stop()
  if M.timer then
    M.timer:stop()
    M.timer:close()
    M.timer = nil
  end
end

return M
