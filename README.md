# devspace-sync.nvim

Neovim plugin that manages [devspace sync](https://www.devspace.sh/docs/configuration/dev/connections/file-sync) processes for bidirectional file synchronization between your local machine and Kubernetes pods.

## Features

- **Auto-start**: Syncing starts automatically when opening a project with a `.devspace-sync.json` config
- **Process monitoring**: Automatically restarts `devspace sync` if the process dies
- **Status parsing**: Tracks sync state (syncing, synced, error) from devspace output
- **Statusline integration**: Shows sync status in vim-airline or any statusline
- **Per-project config**: Each project gets its own `.devspace-sync.json` with target-specific settings
- **Multi-cluster support**: Sync to multiple Kubernetes clusters simultaneously
- **Merged log view**: View logs from all targets in a single buffer

## Requirements

- Neovim >= 0.10
- [devspace](https://www.devspace.sh/docs/getting-started/installation) CLI installed
- `kubectl` access to your Kubernetes cluster(s)

## Installation

Using [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
  "fbous/devspace-sync.nvim",
  config = function()
    require("devspace-sync").setup({
      -- see Configuration below
    })
  end,
}
```

## Configuration

### Plugin setup

Configure your clusters and global defaults in `setup()`:

```lua
require("devspace-sync").setup({
  -- Root directory for local projects. Used to infer remote paths.
  local_root = "~/Code",

  -- Default exclude patterns (applied to all targets unless overridden)
  exclude = { "__pycache__", "*.pyc", ".mypy_cache", "*venv*" },

  -- Cluster presets
  presets = {
    {
      name = "staging",
      pod = "my-app-pod-abc123",
      kubeconfig = "~/.kube/staging",     -- optional
      namespace = "my-namespace",         -- optional
      container = "app",                  -- optional
      remote_root = "/home/user/Code",
    },
    {
      name = "dev",
      pod = "dev-pod-xyz789",
      kubeconfig = "~/.kube/dev",
      remote_root = "/workspace",
    },
  },

  -- Auto-start syncing when entering a directory with .devspace-sync.json
  auto_start = true,

  -- Process health monitoring
  monitor = {
    interval = 5000,  -- check every 5 seconds
  },

  -- Path to devspace binary
  devspace_cmd = "devspace",
})
```

### Project config

Each project has a `.devspace-sync.json` file that specifies which targets to sync and their remote paths. You can create one manually or run `:DevspaceSync` to generate it interactively.

```json
{
  "exclude": ["__pycache__", "*.pyc", "data/"],
  "targets": {
    "staging": {
      "remote_path": "/home/user/Code/my-project"
    },
    "dev": {
      "remote_path": "/workspace/my-project",
      "exclude": ["*.pyc", "node_modules/"]
    }
  }
}
```

- **`exclude`** (top-level): Project-wide override of global excludes
- **`targets`**: Each key matches a preset name. Only listed targets are synced.
  - **`remote_path`** (required): Absolute path on the pod
  - **`exclude`** (optional): Target-specific override
- **Exclude resolution order**: target-level > project-level > global

#### Path inference

When creating a new project config via `:DevspaceSync`, remote paths are inferred automatically:

1. If `cwd` is under `local_root` (e.g. `~/Code/my-project`), the relative path (`my-project`) is appended to each preset's `remote_root`
2. Otherwise, `cwd` is used as the remote path verbatim

You're prompted to confirm before anything is written.

## Commands

| Command | Description |
|---|---|
| `:DevspaceSync` | Initialize config (if none exists) or start syncing |
| `:DevspaceSync start [name]` | Start syncing for one or all targets |
| `:DevspaceSync stop [name]` | Stop syncing for one or all targets |
| `:DevspaceSync restart [name]` | Restart syncing for one or all targets |
| `:DevspaceSync status` | Show status of all targets |
| `:DevspaceSync log [name]` | Show log buffer (merged if no name given) |

All subcommands support tab completion for both subcommand names and target names.

## Statusline

A global `DevspaceSyncStatusLine()` function is provided. Example with vim-airline:

```lua
vim.g.airline_section_x = '%{%luaeval("DevspaceSyncStatusLine()")%} %{&filetype}'
```

Custom highlight groups for the statusline:

```lua
vim.api.nvim_set_hl(0, "DevspaceSyncOk", { fg = "#a8cc8c", bg = "#3a3a3a", bold = true })
vim.api.nvim_set_hl(0, "DevspaceSyncWarn", { fg = "#dbab79", bg = "#3a3a3a", italic = true })
vim.api.nvim_set_hl(0, "DevspaceSyncError", { fg = "#e88388", bg = "#3a3a3a", bold = true })
```

### Status indicators

| Icon | Meaning |
|---|---|
| `Sync:2/2 ✓` | All targets synced |
| `Sync:1/2 ⟳` | Syncing in progress |
| `Sync:0/2 ✗` | Error or dead process |
| *(empty)* | All targets still initializing (no sync activity yet) |

## Health check

Run `:checkhealth devspace-sync` to verify your setup (binary found, kubeconfigs exist, target status).

## How it works

- Each `devspace sync` process runs as a background job via `jobstart()`
- Output is captured into per-target buffers (viewable via `:DevspaceSync log`)
- A timer monitors process health and restarts dead processes automatically
- devspace handles network interruptions internally (retries every 15s), so the plugin only needs to restart fully crashed processes
- Status is parsed from devspace's stdout/stderr output in real time

## License

MIT
