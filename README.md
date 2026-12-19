# codechuman-infra.nvim

The Infrastructure Explorer for Neovim 0.10+ and AstroNvim. This repository owns the tree,
action menus, terminal windows and client integrations. The Lua API stays `lw_infra`.
The separate codechuman.nvim student client is optional. The Learning Platform provider uses DIT. Other providers have no lw dependency. Install its managed CLI with `make dit-setup` or `make dit-update` in
learning-platform-infrastructure. Credentials, Docker access and policy stay in DIT.

## lazy.nvim

Replace the previous lw-infra.nvim spec instead of loading both. Keep your existing
options and custom config callback, including any local Codex terminal mappings.

```lua
return {{
  "bemulima/codechuman-infra.nvim",
  main = "lw_infra", lazy = false,
  opts = {
    lw_path = vim.fn.expand("~/.local/dit/bin/lw"),
    mappings = true, codex_prefix = "k",
  },
}}
```

For development replace the GitHub string with
`dir = "/absolute/path/codechuman-infra.nvim",`. Restart Neovim after changing the
spec. Check `:echo exists(":InfraPsql")` (2) and `:InfraOpen`. Use Lazy update
and restore to manage the plugin independently. The CLI must support the operations
you select.

Run `make test` from this repository. Tests use synthetic resources and local
stand-ins without Docker or Keychain.

Optional global mappings do not overwrite existing normal-mode mappings. Commands:
InfraOpen, InfraRefresh, InfraEnv, InfraDatabase, InfraQuery, InfraRun,
InfraNats, InfraStorage, InfraHealth, InfraLogs, InfraCompare, InfraDBeaver,
InfraCancel. In query buffer use :InfraRun or <C-CR>/<leader>iq.
Restricted SQL currently must be one line; default schema for PostgreSQL
describe/preview/migrations is public. SQL, query/filter values and tool args
travel through bounded stdin JSON, not shell or argv. No writes. Service
health is container state, logs are explicitly blocked pending redaction
policy. Compare is column metadata only and MAIN comparison remains blocked.
DBeaver action links the existing managed project after user confirmation.

Tree is generated from lw registry list, grouped by exact environment ID and
engine. All eight engines have typed local inspection actions. Non-running,
unverified and stale generation targets remain blocked. Selecting a
resource never opens an observed host port. No implicit switching or fallback.
Result buffers are scratch, no swap/undo file/modeline; they contain local
data, not AI context. Do not copy sensitive records into an AI session.
Statusline component: require("lw_infra").statusline().
Cancel kills the local CLI process; bounded relay/engine cleanup remains with
the CLI. Live compatibility and UI timing need acceptance on the target Mac.

Dadbod is an optional future adapter for separately verified GUI/native JDBC
or TLS routes; do not populate DBUI with unverified DSNs or credentials.
This slice uses native typed lw inspection for all engines. Use :InfraCodex to open Codex.

### MAIN PostgreSQL terminal

After [owner setup](https://github.com/bemulima/learning-platform-infrastructure/blob/main/docs/development/dit-main-access.md#interactive-psql),
restart Neovim. Select a running MAIN PostgreSQL resource in `:InfraOpen`,
press Enter and choose **psql · Read Only**. Use `:InfraPsql user` to skip
the menu. The registry status is checked again when opening the terminal.
Try `\dt public.*` and `\d public.table_name`. Ctrl-H/J/K/L switches windows,
`i` resumes input and `\q` exits and closes the split on success.
Errors stay visible. Use Ctrl-\ then Ctrl-N and press `q` to close the split.

## Project configuration v1

Set `project_roots` in your trusted lazy.nvim opts to a list of absolute project
directories. Each directory provides exactly one `.infra.yaml`. The plugin
resolves and deduplicates roots, never scans unrelated repositories and rejects
symlinked files. Omitting the option preserves the original DIT registry.
An explicit list disables implicit discovery. A missing or invalid file produces
a diagnostic, never fallback to another provider. Use `:InfraValidate` to check
configuration offline and `:InfraRefresh` to reload it.

```lua
opts = {
  project_roots = {
    "/path/to/learning-platform-infrastructure",
    "/path/to/library",
  },
  lw_path = vim.fn.expand("~/.local/dit/bin/lw"), -- only needed for DIT
}
```

See [DIT](examples/learning-platform/.infra.yaml), [Compose](examples/compose/.infra.yaml)
and the [editor schema](schema/infra-v1.json). The runtime supports a limited
YAML subset of two-space block mappings, identifier keys, plain or quoted
identifier values, comments and version 1. Limit 64 KiB. No lists, aliases,
tags, commands, interpolations, credentials or URLs. Project names must be
unique. The authoritative validator also checks duplicate keys and DIT scopes.

| Provider | Selection | Check status |
|---|---|---|
| dit | registry main or worktrees | lw registry and existing admission checks |
| docker-compose | project and exact service label in container | single matching container ID and state |
| docker | exact container name | container ID and state |
| direct | trusted IP literal and TCP port | TCP reachability only |
| ssh | trusted SSH config alias | non-interactive authenticated true, strict host keys |
| kubernetes | trusted context, namespace, service | Service UID, not pod readiness |

Select an external row in `:InfraOpen` and press Enter for information or an
explicit status probe. Opening the panel does not connect to remote hosts.
Docker defaults to the current context. Only an exact matching trusted profile
can supply an opener. After a successful check, Enter offers Open. The plugin
rechecks identity before calling the profile. The callback owns client launch,
credential handling and read-only policy. No DIT grants are passed. Remote
checks do not establish database permissions or create tunnels.

Example for the Compose file above, inside opts (replace the absolute filename).
The callback uses a separately provisioned read-only libpq service. Database
roles must enforce read-only access. The YAML database and client are descriptive.

```lua
connections = {
  ["library/local/catalog"] = {
    file = "/path/to/library/.infra.yaml", type = "postgres",
    provider = "docker-compose", context = "desktop-linux",
    open = function(container_id, service_id)
      vim.cmd("botright new")
      vim.fn.jobstart({"psql", "-X", "-w", "service=library_ro"}, {term=true})
      vim.cmd("startinsert")
    end,
  },
}
```

For direct, ssh and kubernetes, omit project and container from YAML, and
set the corresponding fields in the trusted Lua profile instead of context:
`host` and `port`, `alias`, or `context`, `namespace` and `service`.
Do not reuse DIT targets through a second profile.

## Explorer controls

Run `:InfraValidate` to see the loaded files or validation errors in a floating
window. Close it with q or Esc. Run `:InfraOpen` for the project → environment →
group → service tree. TEST uses the project slug when the registry has no
recognisable epic key. The short suffix disambiguates similar worktrees.

| Key | Action |
| --- | --- |
| Enter | Toggle a group or show service actions |
| h / l | Collapse / expand a group |
| i | Inspect the selected service, current state and access reason |
| t | MAIN PostgreSQL terminal or configured external terminal |
| b / d | Configured worktree Dadbod / managed DBeaver project |
| l on a service | Worktree logs with approved redaction policy |
| o | Configured external browser opener |
| r / x | Refresh / cancel pending Explorer requests |
| q | Close the pane |

A running container does not establish read access. The 'check on open' label
means DIT checks the selected resource at request time. Blocked rows retain
information and refresh actions. Empty table metadata only describes what the
current role can see. No additional privileges are granted by the UI.
