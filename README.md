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
`:InfraDBeaver` links the existing managed project after user confirmation.

Tree is generated from lw registry list, grouped by exact environment ID and
engine. All eight engines have typed local inspection actions. Non-running,
unverified and stale generation targets remain blocked. Selecting a
resource never opens an observed host port. No implicit switching or fallback.
Result buffers are scratch, no swap/undo file/modeline; they contain local
data, not AI context. Do not copy sensitive records into an AI session.
Statusline component: require("lw_infra").statusline().
Cancel kills the local CLI process; bounded relay/engine cleanup remains with
the CLI. Live compatibility and UI timing need acceptance on the target Mac.

### PostgreSQL browser

From Infrastructure run `make dit-update dit-check yes=all` and
`make dit-gui-setup dit-gui-check`. Restart Neovim, open `:InfraOpen`,
select PostgreSQL in MAIN or an admitted worktree and press `b`.
The pinned vim-dadbod-ui drawer shows a local read-only section above
regular Dadbod connections. A new drawer replaces Infrastructure in its pane.
Enter toggles a schema or relation. Press `q` or `Esc` to return to the same
Infrastructure selection. An already open DBUI keeps its own window and keys.
Press `f` to choose a schema-qualified relation in the current snapshot.
The picker displays the visible column count and opens the selected table
even when its schema is folded. Use a searchable vim.ui.select provider for
type-to-filter. No additional SQL runs on selection. A partial header means
the picker only covers the loaded part of the catalog.
Repeat b in Infrastructure to fetch a new snapshot. The DIT section uses the drawer's internal
rendering API and a fixed lw catalog read capped at 500 columns. It creates
no Dadbod connection, saves no URL and has no SQL editor or data preview.
For TEST configure admissions, access_file and approval_sha256 as for reads.

After updating the plugin, restart Neovim. `:InfraRefresh` reloads resources only.
In the Infrastructure tree put the cursor on a running PostgreSQL database.
Press `d` in Normal mode and choose Open DBeaver, or press Enter and select
Open in DBeaver. The confirmation defaults to Cancel.
The managed DIT project must already be linked in the default workspace.
The default state directory is `~/.local/dit/dbeaver`, configurable with
`dbeaver_state_dir`. TEST routes require `routes_file` and `routes_sha256`.
A current TLS route and matching managed descriptor are mandatory.
For local MAIN with the default installed profile, enable password retrieval
via CLI in DBeaver Preferences → Connections. Close DBeaver and review
`make dit-dbeaver services=all yes=all` in Infrastructure once. Selecting
Open DBeaver reuses the broker or starts an eight-hour session for the
same approved plan. This does not change servers or renew grants. Use
`make dit-dbeaver-status` and `make dit-dbeaver-stop` in Infrastructure.
A launch request cannot confirm that the GUI connected.

Use :InfraCodex to open Codex.

### MAIN PostgreSQL terminal

After [owner setup](https://github.com/bemulima/learning-platform-infrastructure/blob/main/docs/dit/technical/access-control.md#подготовка-main-и-интерактивный-psql),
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
| b / d | PostgreSQL schema browser / open approved DBeaver connection |
| l on a service | Worktree logs with approved redaction policy |
| o | Open Web UI for Mailpit or MinIO, or configured external opener |
| r / x | Refresh / cancel pending Explorer requests |
| q | Close the pane |

A running container does not establish read access. The 'check on open' label
means DIT checks the selected resource at request time. Blocked rows retain
information and refresh actions. Empty table metadata only describes what the
current role can see. No additional privileges are granted by the UI.

## PostgreSQL and Codex terminal windows

The plugin owns both terminal types. Remove the old personal
`require("dit_terminal").setup(...)` hook on upgrade. Keep `main = "lw_infra"`.
Each tab and project has its own Codex session and most recently focused psql
session. `:InfraPsql user` explicitly starts a new session. Use the toggle to
resume an existing session. A hidden psql session still expires on schedule.

| Mode | Key | Action |
| --- | --- | --- |
| Terminal | Esc Esc | Normal mode |
| Terminal | Ctrl-H/J/K/L | Move left/down/up/right, leaving fullscreen |
| Both | Alt-Up / Alt-Down | Grow / shrink by three lines |
| Normal | i | Resume input |
| Normal | q | Hide the live terminal or close a failed one |
| Normal | Space i t | Toggle psql |
| Normal | Space i f | Expand / restore psql |
| Normal | Space i q | End psql (except inside the SQL editor, where it runs the query) |
| Normal | Space i Q | Open SQL editor |
| Normal | Space k k / Space k f | Toggle / expand Codex with codex_prefix = "k" |

Use `\q` in psql to end the session normally. Successful exits close the
split. Visible failures stay open. Hidden failures notify and release the buffer.
With no DB session, select a database in the loaded Explorer first.
Use `:InfraPsqlToggle`, `:InfraPsqlFull`, `:InfraPsqlClose`, `:InfraCodex`
or `:InfraCodexFull` if keys are taken. Terminal apps must forward Alt-arrow
sequences. In Normal mode `:resize +3` also works.

Example lazy.nvim options (omit keys to keep defaults):

```lua
opts = {
  mappings = true, codex_prefix = "k",
  terminal = {
    height = 0.40, step = 3,
    keys = { normal = "<Esc><Esc>", grow = "<M-Up>", shrink = "<M-Down>" },
  },
  shortcuts = { InfraPsqlToggle = "<leader>it", InfraPsqlClose = "<leader>iq" },
}
```

### Local web consoles

After updating Infrastructure with `make dit-update dit-check yes=all`, restart
Neovim and use `:InfraOpen`. On a running Mailpit or MinIO resource press
`o` or choose **Open Web UI** with Enter. Press `x` to cancel the check.

DIT resolves the selected environment again before each launch. Only a
single approved local mapping for Mailpit 8025 or MinIO Console 9001 is
eligible. For local MAIN run `make main-minio-console` in Infrastructure, then `make dit-auth`. Port 9000 serves S3.
The plugin checks for HTTP 200 HTML with curl without following redirects.
It passes only the local root URL to the default browser. Browser sessions
have their own permissions and can allow writes.

For another project's direct browser service (including Grafana or RabbitMQ
Management), set `web_ui=true`, `host="127.0.0.1"` and the numeric UI port in
its trusted Lua connection profile. Run **Check status** before pressing `o`.
Only use this for local HTTP consoles serving HTML directly at the root.

### Native metadata clients

Run `:InfraClients` to see executable paths or installation links. Discovery
does not authenticate or test permissions. In DIT use **Native CLI · check
availability** on the selected service. Press `n` on a running DIT service in MAIN or an admitted TEST to open
the scoped CLI terminal. Use the commands listed below. Each command starts
a fresh client. Keep `t` for the persistent DIT connection.

ClickHouse runs the image's clickhouse-client with a fixed metadata batch.
For tt, nats and mc the endpoint is a one-request DIT gateway. It translates
the client request into an authorized live metadata read. No client script
or arbitrary NATS subject is forwarded. These are restricted commands, not
general-purpose shells. Install the current lw release before using `n`.
Run `make dit-native-check scope=main` or `scope=test` in Infrastructure.

For a separate local direct MinIO project with `client: mc`, configure
`mc_dir` (absolute directory containing the MinIO Client config.json) and
`mc_alias` in the trusted connection profile. Use the MinIO executable,
a dedicated read-only account, and an alias matching the configured
`http://127.0.0.1:<port>` S3 endpoint. After **Check status**, select
**List buckets (mc)**. The only invocation is a fixed bucket listing.
Press q in Normal mode to dismiss the output. Do not use DIT endpoints.

### DIT read-only terminal

On an approved ClickHouse, Tarantool, NATS or MinIO resource, press `t` or
select **DIT metadata · Read Only**. The first request runs immediately.
Use `help` for commands and `q` to exit. This is a restricted lw prompt.
The persistent terminal uses the lw drivers directly.

| Engine | Commands |
| --- | --- |
| ClickHouse | tables, schema, describe TABLE |
| Tarantool | spaces, describe SPACE |
| NATS | streams, info STREAM, consumers STREAM, consumer STREAM CONSUMER |
| MinIO | buckets |

Set trusted plugin options main_access_file and main_access_sha256 for MAIN.
For TEST use admissions, access_file and approval_sha256 or the environment
variables DIT_TEST_ADMISSIONS, DIT_TEST_ACCESS_FILE and DIT_TEST_ACCESS_SHA256.
Use `make dit-clients-access-check` in Infrastructure to verify existing grants.

After `make dit-access engines=infra` verifies an authorized profile, the
installed lw can load the saved service references for the metadata terminal.
Explicit access options take precedence. Update lw before restarting Neovim.
The Explorer requests approved TEST admissions with `registry list --service-profile`.

## One acceptance session for DIT-78

Keep this checkout next to learning-platform-infrastructure. Quit DBeaver
with Cmd+Q and run `make dit-accept yes=all` in Infrastructure. The command
checks or installs the pinned Dadbod packages, upgrades the launch observer,
verifies the MAIN broker and opens an isolated Neovim with this checkout.
No edits to init.lua or lazy-lock.json. The right pane lists the checks.
Exit DBeaver before closing the Neovim session to inspect the repair status.
The configured profile determines the PostgreSQL columns that can be read.
The session checks all 16 PostgreSQL catalogs and probes the four native
clients separately per environment. The isolated leader is Space.
With `yes=all`, MAIN preparation, stopping the local broker for a cold launch
and running the temporary Book Catalog container are selected automatically.
Run `make dit-accept` without the flag to choose each option with [y/N].
Enter skips an option. Server changes still require separate confirmation.
For a cold launch press d on MAIN user before opening DBeaver manually.
The example opener requires the exact container ID created by this run
on desktop-linux. On exit only that one-off example is stopped and removed.
It cannot replace an existing dit-book-catalog project.

For a separately admitted TEST use the local paths and approval digests
DIT_TEST_ADMISSIONS, DIT_TEST_ACCESS_FILE, DIT_TEST_ACCESS_SHA256,
DIT_TEST_ROUTES_FILE and DIT_TEST_ROUTES_SHA256. The last two specify
an approved DBeaver route file and its independent SHA-256. The TEST
TLS broker and project descriptors must already be ready. ClickHouse
`d` requires TEST and a pinned route. MAIN ClickHouse uses the metadata
console. The GUI receipt must match the selected database, environment,
project, generation, engine and connection. A launch receipt is only a
request to open DBeaver.

## Independent Compose project

[Book Catalog](examples/book-catalog/.infra.yaml) has its own Compose project,
a synthetic two-row seed and a local socket. The disposable instance has no
host ports, no network and no persistent database volume. Local socket access
inside this demonstration container is trusted. Use synthetic data only.
The example connects as catalog_reader, with SELECT on books and no write
grants. No DIT, Python or Learning Platform checkout is required.

Copy the example directory into a trusted location. With Docker running,
start the example from that directory with `docker compose up -d --wait`
only when you intend to create the disposable container. For the Lua config
use `opts = dofile("/absolute/path/book-catalog/profile.lua")`. To add it
to an existing setup, append its project root and merge its connections
table. Run :InfraValidate, then :InfraOpen → Book Catalog → local → catalog
→ Enter → Check status. Use t after a successful check. Quit with \q.
To remove only this disposable example run `docker compose down` from its
directory. Stopping the container discards the example rows.

For your own project copy .infra.yaml, give it a unique name and set
project to the actual Compose project label. Set container to the service
label and bind a trusted opener under project/environment/service with
the canonical config filename. Keep credentials and shell commands out
of YAML. A status probe alone does not establish read permissions.

## Upgrade, migration and rollback

1. Record your current plugin revision and local options. Disable the old
   lw-infra.nvim spec and remove its runtimepath entry. Keep the options
   and one setup call under the spec at the top of this page.
2. Restart Neovim, run :InfraValidate, :verbose command InfraOpen and
   :lua print(vim.inspect(vim.api.nvim_get_runtime_file("lua/lw_infra/init.lua",true))).
   Expect a single implementation. Check :verbose nmap <leader>ii for
   personal mapping conflicts. Use opts.shortcuts to move the action.
3. Use Lazy update for this plugin, or update the local checkout if using
   dir. For rollback restore the prior lockfile and run Lazy restore, or
   point dir at a separate checkout of the recorded revision. Restore the
   previous spec only after disabling the new one. Restart Neovim.
4. `make test` includes the no-Python/no-lw migration and isolation fixture.
   `make test-dadbod` requires both pinned packages and the sibling
   Infrastructure checkout for the acceptance fixture. `make bench` uses
   disposable PostgreSQL 16 and the same seed. Override PGBIN if needed.
   It measures persistent psql startup, lookup and description versus
   a one-shot catalog read via psql plus actual Dadbod drawer rendering,
   automated selection and expansion. The user typing time, DIT admission,
   Docker, network and GUI login are outside the measurement.
