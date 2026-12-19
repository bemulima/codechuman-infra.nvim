# codechuman-infra.nvim

The Infrastructure Explorer for Neovim 0.10+ and AstroNvim. This repository owns the tree,
action menus, terminal windows and client integrations. The Lua API stays `lw_infra`.
The separate codechuman.nvim student client is optional. The first provider is Learning
Platform DIT. Install its managed CLI with `make dit-setup` or `make dit-update` in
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
you select. Project YAML, additional providers and the redesigned tree are future work.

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
