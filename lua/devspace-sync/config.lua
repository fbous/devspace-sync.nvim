local M = {}

M.defaults = {
  local_root = nil,
  exclude = {},
  presets = {},
  monitor = {
    interval = 5000,
  },
  devspace_cmd = "devspace",
  auto_start = true,
}

function M.apply(user_config)
  local config = vim.tbl_deep_extend("force", M.defaults, user_config or {})

  if config.local_root then
    config.local_root = vim.fn.expand(config.local_root)
  end

  for _, preset in ipairs(config.presets) do
    if preset.kubeconfig then
      preset.kubeconfig = vim.fn.expand(preset.kubeconfig)
    end
    if preset.remote_root then
      preset.remote_root = preset.remote_root:gsub("/$", "")
    end
  end

  return config
end

function M.get_preset(config, name)
  for _, preset in ipairs(config.presets) do
    if preset.name == name then
      return preset
    end
  end
  return nil
end

function M.infer_remote_path(config, preset, cwd)
  local local_root = config.local_root
  if local_root and vim.startswith(cwd, local_root) then
    local relative = cwd:sub(#local_root + 2) -- skip trailing /
    return preset.remote_root .. "/" .. relative
  end
  return cwd
end

function M.read_project_config(dir)
  local path = dir .. "/.devspace-sync.json"
  local f = io.open(path, "r")
  if not f then
    return nil
  end
  local content = f:read("*a")
  f:close()
  local ok, parsed = pcall(vim.json.decode, content)
  if not ok then
    vim.notify("devspace-sync: failed to parse " .. path, vim.log.levels.ERROR)
    return nil
  end
  return parsed
end

function M.write_project_config(dir, project_config)
  local path = dir .. "/.devspace-sync.json"
  local encoded = vim.json.encode(project_config)
  -- Pretty print with 2-space indent
  local pretty = vim.fn.system({ "python3", "-m", "json.tool", "--indent", "2" }, encoded)
  if vim.v.shell_error ~= 0 then
    pretty = encoded
  end
  local f = io.open(path, "w")
  if not f then
    vim.notify("devspace-sync: failed to write " .. path, vim.log.levels.ERROR)
    return false
  end
  f:write(pretty)
  f:close()
  return true
end

function M.resolve_exclude(global_config, project_config, target_name)
  -- target-level > project-level > global
  if project_config and project_config.targets and project_config.targets[target_name] then
    local target = project_config.targets[target_name]
    if target.exclude then
      return target.exclude
    end
  end
  if project_config and project_config.exclude then
    return project_config.exclude
  end
  return global_config.exclude
end

return M
