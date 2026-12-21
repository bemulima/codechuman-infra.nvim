-- DIT-10: local developer explorer; no Student client dependencies.
local client_module = require("lw_infra.client")
local view = require("lw_infra.view")
local config = require("lw_infra.config")
local providers = require("lw_infra.providers")
local terminal = require("lw_infra.terminal")
local M = {}
local state = { resources = {}, collapsed = {}, nodes = {}, serial = 0 }
local ACTIONS = {
  postgres = {
    { "Tables", "database_tables" }, { "Schema", "database_schema" },
    { "Describe table", "database_describe", { "table" } },
    { "Preview columns", "database_preview", { "table", "columns" } },
    { "Migration status", "database_migrations", { "table", "style" } },
    { "SQL query", "query" },
  },
  clickhouse = {
    { "Tables", "database_tables" }, { "Schema", "database_schema" },
    { "Describe table", "database_describe", { "table" } },
    { "Preview columns", "database_preview", { "table", "columns" } },
    { "SQL query", "query" },
  },
  manticore = {
    { "Indexes", "search_indexes" }, { "Describe index", "search_describe", { "index" } },
    { "Search", "search_query", { "index", "query" } },
  },
  tarantool = {
    { "Spaces", "tarantool_spaces" }, { "Describe space", "tarantool_describe", { "space" } },
    { "Select tuples", "tarantool_select", { "space" } },
  },
  nats = {
    { "Streams", "nats_streams" }, { "Stream info", "nats_stream_info", { "stream" } },
    { "Consumers", "nats_consumers", { "stream" } },
    { "Consumer info", "nats_consumer_info", { "stream", "consumer" } },
    { "Message metadata", "nats_messages", { "stream", "sequence" } },
  },
  minio = {
    { "Buckets", "storage_buckets" }, { "Object metadata", "storage_objects", { "bucket", "prefix" } },
  },
  mailpit = { { "Message metadata", "mail_messages" } },
  redis = { { "SCAN keys", "redis_scan", { "prefix", "cursor" } },
            { "GET", "redis_get", { "key" } } },
}

local function notify(code)
  vim.notify("DIT: " .. code, vim.log.levels.WARN)
end
local function safe_code(value)
  local code = value and value.code
  if type(code) == "string" and #code <= 96 and code:match("^[A-Z0-9_]+$") then return code end
  return "LOCAL_OPERATION_BLOCKED"
end
local function valid(buf) return buf and vim.api.nvim_buf_is_valid(buf) end
local function context(resource, op)
  return { environment_id = resource.environment_id, connection_id = resource.connection_id,
    generation = resource.generation, engine = resource.engine, resource = resource.resource,
    operation = op, local_only = true }
end

local function show(context_value, value)
  local buf = view.scratch("result", context_value, view.result_lines(context_value, value), false)
  vim.cmd("botright new")
  vim.api.nvim_win_set_buf(0, buf)
  vim.wo.statusline = " DIT | " .. context_value.environment_id .. " | READ ONLY "
  vim.keymap.set("n", "q", "<cmd>close<CR>", { buffer = buf, silent = true })
  return buf
end

local ns = vim.api.nvim_create_namespace("InfraExplorer")
local function panel(label, lines)
  table.insert(lines, 1, label)
  table.insert(lines, 2, "")
  lines[#lines+1] = ""
  lines[#lines+1] = "q close"
  local buf = view.scratch("info", {environment_id="ALL",local_only=true},lines,false)
  local width = math.min(82, vim.o.columns-6)
  local height = math.min(#lines+3, vim.o.lines-5)
  vim.api.nvim_open_win(buf,true,{relative="editor",border="rounded",style="minimal",
    row=math.floor((vim.o.lines-height)/2)-1,col=math.floor((vim.o.columns-width)/2),
    width=width,height=height})
  vim.wo.wrap=true
  vim.api.nvim_buf_set_extmark(buf,ns,0,0,{end_col=#label,hl_group="Title"})
  for _, key in ipairs({"q","<Esc>"}) do
    vim.keymap.set("n",key,"<cmd>close<CR>",{buffer=buf,silent=true})
  end
end

local function info(node)
  if node.kind == "external" then
    local r=node.target
    panel(r.id,{r.provider.." / "..r.spec.type, "Client: "..r.spec.client,
      "Status: "..r.status, r.file, "Enter → Check status to verify the target."})
  elseif node.kind == "resource" then
    local r=node.resource
    local hint = "Access is checked when opening. The registry alone does not grant access."
    if r.state ~= "RUNNING" then hint="Check container state and refresh with r."
    elseif r.access_status == "BLOCKED_AUTHORITY" then hint="Check make dit-auth-status."
    elseif r.kind=="main" and r.engine=="clickhouse" then
      hint="No automatic MAIN JDBC route. Use t or n with an approved metadata profile."
    elseif r.access_status:match("^BLOCKED") then hint="No approved read route. Check the provider configuration."
    elseif r.kind=="worktree" and (r.engine=="postgres" or r.engine=="clickhouse") then
      hint="TEST needs its own admission. For d configure a pinned TLS route and synced project."
    elseif r.kind=="main" and r.engine=="postgres" then
      hint="t opens read-only psql. Check access with make dit-access-status."
    end
    panel(r.engine.." / "..r.resource,{"Project: "..r.project,"Environment: "..r.environment_id,
      "Container: "..r.state,"Access: "..r.access_status,"ID: "..r.connection_id,
      r.database and ("Database: "..r.database) or "",hint})
  end
end

local function repaint()
  if not valid(state.buf) then return end
  local win=vim.fn.win_findbuf(state.buf)[1]
  local cursor=win and vim.api.nvim_win_get_cursor(win)[1]
  local current=state.nodes[cursor]
  local wanted=state.restore or (current and current.key)
  local lines,nodes,marks=view.tree(state.resources,state.filter,state.collapsed,{
    external=state.external, name=state.dit and state.dit.name, errors=state.errors,
    progress=state.progress,width=win and vim.api.nvim_win_get_width(win)})
  state.nodes=nodes
  vim.bo[state.buf].modifiable=true
  vim.api.nvim_buf_set_lines(state.buf,0,-1,false,lines)
  vim.bo[state.buf].modifiable=false
  vim.api.nvim_buf_clear_namespace(state.buf,ns,0,-1)
  for _, m in ipairs(marks) do
    vim.api.nvim_buf_set_extmark(state.buf,ns,m[1],m[2],{end_col=m[3],hl_group=m[4]})
  end
  if win and wanted then
    for i,node in pairs(nodes) do
      if node.key==wanted then vim.api.nvim_win_set_cursor(win,{i,0}); break end
    end
  end
  if not state.loading then state.restore=nil end
end

local function discover()
  if not state.opts.project_roots then
    return nil, {main=true,worktrees=true}, {}
  end
  local projects, errors = config.load(state.opts.project_roots)
  local external, dit = providers.discover(projects, state.opts)
  if not external then return {}, {}, {dit} end
  if #projects == 0 and #errors == 0 then errors[1] = "No trusted project roots" end
  return external, dit, errors
end

function M.refresh()
  state.serial = state.serial + 1
  local serial = state.serial
  if state.cancel then state.cancel(); state.cancel = nil end
  for _, r in ipairs(state.external or {}) do if r.cancel then r.cancel() end end
  if state.read_cancel then state.read_cancel(); state.read_cancel=nil end
  local win=valid(state.buf) and vim.fn.win_findbuf(state.buf)[1]
  local selected=win and state.nodes[vim.api.nvim_win_get_cursor(win)[1]]
  state.restore=selected and selected.key or state.restore
  state.resources = {}
  state.external, state.dit, state.errors = discover()
  state.loading=next(state.dit) ~= nil
  state.progress=state.loading and "Loading registry…   x cancel" or nil
  repaint()
  if not next(state.dit) then return end
  state.cancel = providers.registry(state.client, state.dit, function(resources, err)
    if serial ~= state.serial then return end
    state.cancel = nil
    state.loading,state.progress=false,nil
    if err then
      table.insert(state.errors, err)
      notify(err)
      repaint()
      return
    end
    state.resources = resources
    if state.filter then
      local exists = false
      for _, r in ipairs(resources) do if r.environment_id == state.filter then exists = true end end
      if not exists then state.filter = nil end
    end
    repaint()
  end)
end

local function provider_menu(r, shortcut)
  local serial = state.serial
  local function choose(choice)
    if not choice or serial ~= state.serial then return end
    if choice == "Connection information" then
      info({kind="external",target=r})
      return
    end
    if r.busy then return end
    r.busy = true
    local function done(status, identity)
      if serial ~= state.serial then return end
      r.busy, r.cancel, r.status, r.identity = false, nil, status, identity
      repaint()
    end
    local cancel
    if choice == "Check status" then cancel = providers.check(r, done)
    else cancel = providers.open(r, done, function() return serial == state.serial end) end
    if r.busy then r.cancel, r.status = cancel, "CHECKING"; repaint() end
  end
  local actions=providers.actions(r)
  if shortcut then
    if actions[3] then choose(actions[3]) else notify("CHECK_STATUS_OR_PROFILE") end
  else vim.ui.select(actions,{prompt=r.id},choose) end
end

local function current_node()
  if vim.api.nvim_get_current_buf() ~= state.buf then return nil end
  return state.nodes[vim.api.nvim_win_get_cursor(0)[1]]
end

local function choose_resource(predicate, callback)
  local node = current_node()
  if node and node.kind == "resource" and predicate(node.resource) then
    callback(node.resource); return
  end
  local rows = {}
  for _, r in ipairs(state.resources) do
    if (not state.filter or r.environment_id == state.filter) and predicate(r) then
      rows[#rows + 1] = r
    end
  end
  vim.ui.select(rows, { prompt = "DIT resource (exact environment)",
    format_item = function(r) return r.environment_id .. " | " .. r.engine .. "/" .. r.resource end },
    function(row) if row then callback(row) end end)
end

local function choose_environment(callback, include_all)
  local ids, seen = {}, {}
  if include_all then ids[#ids + 1] = "ALL" end
  for _, r in ipairs(state.resources) do
    if not seen[r.environment_id] then
      ids[#ids + 1] = r.environment_id; seen[r.environment_id] = true
    end
  end
  vim.ui.select(ids, { prompt = "DIT environment" }, function(id)
    if id then callback(id) end
  end)
end

function M.environment()
  choose_environment(function(id)
    state.filter = id == "ALL" and nil or id
    if id == "ALL" then state.filter = nil end
    repaint()
  end, true)
end

local function read(resource, operation, values)
  if not resource.generation or resource.state ~= "RUNNING"
    or not (resource.access_status == "PENDING_EXACT_CONTAINER_BINDING"
      or resource.access_status == "PENDING_READONLY_BINDING"
      or resource.access_status == "PENDING_MAIN_READONLY_BINDING") then
    show(context(resource, operation), { status = "BLOCKED", code = resource.access_status })
    return
  end
  local bound = context(resource, operation)
  local args = vim.tbl_extend("force", values or {}, { resource = resource.connection_id,
    limit = state.opts.limit or 20 })
  local request = vim.json.encode({ tool = operation, arguments = args, generation = resource.generation })
  if state.read_cancel then state.read_cancel() end
  state.progress="Loading "..resource.resource.."…   x cancel"
  repaint()
  local serial=state.serial
  state.read_cancel = state.client:run({ "inspect", "read", "--env", bound.environment_id },
    { admissions = resource.kind ~= "main", read = resource.kind ~= "main", main = resource.kind == "main",
      main_read = resource.kind == "main", stdin = request }, function(value, err)
      if serial~=state.serial then return end
      state.read_cancel,state.progress=nil,nil
      repaint()
      if err then notify(err); return end
      if value.status == "PASS" and (value.connection_id ~= bound.connection_id
        or value.environment_id ~= bound.environment_id or value.generation ~= bound.generation) then
        notify("LOCAL_RECEIPT_IDENTITY_DRIFT"); return
      end
      show(bound, value.status == "BLOCKED"
        and { status = "BLOCKED", code = safe_code(value) } or value)
    end)
end

function M.run_query()
  local buf = vim.api.nvim_get_current_buf()
  local ok, bound = pcall(vim.api.nvim_buf_get_var, buf, "lw_infra_context")
  if not ok or bound.operation ~= "sql-editor" then notify("SQL_EDITOR_REQUIRED"); return end
  local selected
  for _, r in ipairs(state.resources) do
    if r.connection_id == bound.connection_id and r.environment_id == bound.environment_id
      and r.generation == bound.generation then selected = r; break end
  end
  if not selected then notify("INSPECT_STALE_SELECTION_REFRESH_REQUIRED"); return end
  local sql = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
  if #sql == 0 or #sql > 4096 or sql:find("[\r\n]") then notify("SINGLE_LINE_SQL_REQUIRED"); return end
  read(selected, "database_query", { sql = sql })
end

local function query_editor(resource)
  local buf = view.scratch("query", context(resource, "sql-editor"), { "" }, true)
  vim.bo[buf].filetype = "sql"
  vim.cmd("botright new")
  vim.api.nvim_win_set_buf(0, buf)
  vim.wo.statusline = " DIT | " .. resource.environment_id .. " | SQL READ ONLY "
  vim.keymap.set("n", "<C-CR>", M.run_query, { buffer = buf, silent = true, desc = "Run DIT SQL" })
  vim.keymap.set("n", "<leader>iq", M.run_query, { buffer = buf, silent = true })
  return buf
end

local function prompt_fields(fields, index, values, callback)
  if not fields or index > #fields then callback(values); return end
  local field = fields[index]
  vim.ui.input({ prompt = "DIT " .. field .. ": " }, function(input)
    if input == nil then return end
    if field == "sequence" or field == "cursor" then
      -- Lua numbers cannot represent all uint64 values. Reject inexact integers.
      local number = tonumber(input)
      if not number or number < 0 or number > 9007199254740991 or number % 1 ~= 0 then
        notify("INTEGER_REQUIRED"); return
      end
      input = number
    elseif field == "columns" then
      input = vim.split(input, ",", { plain = true, trimempty = true })
    end
    values[field] = input
    prompt_fields(fields, index + 1, values, callback)
  end)
end

local function main_postgres(r)
  return r.kind == "main" and r.environment_id == "main" and r.engine == "postgres"
    and r.state == "RUNNING" and r.access_status == "PENDING_MAIN_READONLY_BINDING" and r.generation ~= nil
end

local function psql(name, resource, full)
  if state.opts.project_roots then
    local _, dit = discover()
    if not dit.main then notify("PSQL_MAIN_REQUIRED"); return end
  end
  if not state.client.path then notify("LW_UNAVAILABLE"); return end
  if resource and not main_postgres(resource) then notify("PSQL_MAIN_REQUIRED"); return end
  if not name:match("^[a-z][a-z0-9_-]*$") or #name > 63 then notify("INVALID_RESOURCE"); return end
  local argv = { state.client.path, "psql", resource and resource.connection_id or name }
  if resource then vim.list_extend(argv, { "--generation", resource.generation }) end
  local env = {}
  for _, key in ipairs({ "PATH", "HOME", "USER", "LOGNAME", "TMPDIR", "TERM" }) do
    if vim.env[key] then env[key] = vim.env[key] end
  end
  terminal.start("psql",argv,{clear_env=true,env=env},
    {environment_id="main",resource=name,operation="psql",local_only=true},full)
end

local cli=require("lw_infra.cli")
local function resource_actions(resource, shortcut)
  local serial = state.serial
  local actions = {}
  local online = resource.state == "RUNNING" and resource.generation
    and not resource.access_status:match("^BLOCKED")
  if main_postgres(resource) then actions[1] = { "t  Open psql · Read Only", "psql" } end
  if online then
    if resource.engine == "mailpit" or resource.engine == "minio" then
      table.insert(actions, {"o  Open Web UI", "browser"})
    end
    local sql = resource.engine == "postgres" or resource.engine == "clickhouse"
    for index, item in ipairs(ACTIONS[resource.engine] or {}) do
      if not sql or resource.kind ~= "main" or index <= 3 then table.insert(actions, item) end
    end
    if resource.engine=="postgres" then
      table.insert(actions, {"b  Dadbod UI · schemas / tables / columns","dadbod"})
      table.insert(actions, {"d  Open in DBeaver · approved TLS only","dbeaver"})
    elseif sql and resource.kind == "worktree" and state.opts.dadbod and vim.fn.exists(":DB")==2
      and state.opts.admissions and state.opts.access_file and state.opts.approval_sha256
      and resource.access_status=="PENDING_EXACT_CONTAINER_BINDING" then
      table.insert(actions, {"b  Browse with Dadbod","dadbod"})
    end
    if resource.kind=="worktree" and resource.service and state.opts.log_policy
      and state.opts.log_policy_sha256 and state.opts.admissions then
      table.insert(actions, {"l  Structured logs","logs"})
    end
    if resource.engine=="clickhouse" and resource.kind=="worktree" and state.opts.admissions
        and state.opts.routes_file and state.opts.routes_sha256 then
      table.insert(actions, {"d  Open in DBeaver · approved TLS only","dbeaver"})
    end
  end
  if cli.supported(resource.engine) then
    if online then
      table.insert(actions,1,{"t  DIT metadata · Read Only","console"})
      table.insert(actions,2,{"n  "..cli.label(resource.engine).." via DIT · Read Only","native"})
    end
    table.insert(actions, {"Native CLI · check availability","cli"})
  end
  table.insert(actions, {"i  Connection information","info"})
  table.insert(actions, {"r  Refresh","refresh"})
  local function choose(action)
    if not action or serial ~= state.serial then return end
    local op=action[2]
    if op=="info" then info({kind="resource",resource=resource}); return end
    if op=="refresh" then M.refresh(); return end
    if op=="console" or op=="native" then
      local argv,err=cli.console(state.client,resource,op=="native")
      if not argv then
        panel(resource.engine.." / "..resource.environment_id,{err,
          resource.kind=="main" and "Check lw main access-plan --json. PostgreSQL access does not grant this service."
            or "Configure admissions, access_file and approval_sha256 for this TEST."})
        return
      end
      local env={}
      for _,k in ipairs({"PATH","HOME","TMPDIR","TERM","USER","LOGNAME"}) do env[k]=vim.env[k] end
      terminal.start("metadata",argv,{clear_env=true,env=env},context(resource,"metadata"))
      return
    end
    if op=="cli" then panel(resource.engine.." CLI",cli.report(resource.engine)); return end
    if op=="browser" then
      if state.read_cancel then state.read_cancel() end
      state.progress="Checking "..resource.engine.." Web UI…   x cancel"
      repaint()
      state.read_cancel=require("lw_infra.browser").open(state.client,resource,function(err)
        if serial ~= state.serial then return end
        state.progress,state.read_cancel=nil,nil
        repaint()
        if not err then return end
        local hints = {
          WEB_PORT_UNAVAILABLE = resource.engine=="minio"
            and "No approved local MinIO console on 9001/tcp. Port 9000 is the S3 API."
            or "No approved local Mailpit UI on 8025/tcp.",
          WEB_HTML_UNAVAILABLE = "Expected an available HTML page without redirects.",
          LOCAL_RESPONSE_INVALID = "Update lw with make dit-update dit-check.",
        }
        panel(resource.environment_id.." / "..resource.engine.." Web UI",
          {err,hints[err] or "Refresh the registry and check access."})
      end)
      return
    end
    if op=="psql" then psql(resource.resource, resource); return end
    if op=="logs" then M.logs(resource); return end
    if (resource.engine=="postgres" and op=="dadbod") or op=="dbeaver" then
      local pg=require("lw_infra.pg")
      local gui=op=="dbeaver"
      local function busy()
        return gui and state.read_cancel and state.read_cancel==state.dbeaver_cancel
      end
      if busy() then return notify("DBeaver check already running · x to cancel") end
      local function launch()
        if busy() then return end
        if serial~=state.serial then return end
        if state.read_cancel then state.read_cancel() end
        state.progress=gui and resource.kind=="main" and "Checking DBeaver broker and TLS…   x cancel"
          or (gui and "Checking TEST broker and TLS…   x cancel" or "Checking PostgreSQL access…   x cancel")
        repaint()
        local cancel
        cancel=pg.open(state,resource,gui,function(err,msg,value)
          if serial~=state.serial then return end
          state.progress,state.read_cancel=nil,nil
          repaint()
          if err then
            panel(resource.environment_id.." / "..resource.resource,{err,gui
              and (resource.kind=="main" and pg.broker_hint(err)
                or "Requires a synced DIT project and approved TLS broker. Try b for Dadbod UI.")
              or "Check PostgreSQL access and make dit-gui-check."})
            return
          end
          if value and not pcall(pg.show,resource,value,state.buf) then return notify("DBUI_RENDER_FAILED") end
          notify(msg)
        end,function(stage)
          if serial~=state.serial or not cancel or state.read_cancel~=cancel then return end
          local label=({START="Starting broker",OPEN="Checking selected route"})[stage]
          local role=tonumber(stage:match("^ROLE (%d+)$"))
          local tls=stage:match("^TLS ([12])$")
          if role and role>=1 and role<=16 then label="Role "..role.."/16" end
          if tls then label="TLS "..tls.."/2" end
          if label then
            state.progress="DBeaver · "..label.."…   x cancel"
            repaint()
          end
        end)
        state.read_cancel=cancel
        state.dbeaver_cancel=gui and cancel or nil
      end
      if gui then
        vim.ui.select({"Cancel","Open DBeaver"},{prompt=resource.environment_id.." / "..resource.resource},
          function(_,idx) if idx==2 then launch() end end)
      else launch() end
      return
    end
    if op=="dadbod" then M.dadbod(resource); return end
    if op=="query" then query_editor(resource); return end
    prompt_fields(action[3], 1, {}, function(args)
      if serial == state.serial then read(resource, op, args) end
    end)
  end
  if shortcut then
    if shortcut=="psql" and cli.supported(resource.engine) then shortcut="console" end
    for _, action in ipairs(actions) do if action[2]==shortcut then choose(action); return end end
    notify("ACTION_UNAVAILABLE")
    return
  end
  vim.ui.select(actions, {
    prompt = resource.environment_id .. " / " .. resource.resource,
    format_item = function(action) return action[1] end,
  }, choose)
end

function M.open()
  if valid(state.buf) then
    if require("lw_infra.pg").back(state.buf) then return end
    for _, win in ipairs(vim.fn.win_findbuf(state.buf)) do
      if vim.api.nvim_win_is_valid(win) then vim.api.nvim_set_current_win(win); return end
    end
  end
  local buf = view.scratch("explorer", { environment_id = "ALL", operation = "explorer",
    local_only = true }, { "Loading registry..." }, false)
  state.buf = buf
  vim.cmd("topleft vertical new")
  vim.api.nvim_win_set_buf(0, buf)
  vim.api.nvim_win_set_width(0, state.opts.width or 52)
  vim.wo.wrap = false
  vim.wo.number = false
  vim.wo.relativenumber = false
  vim.wo.cursorline = true
  vim.wo.signcolumn = "no"
  local function map(key, fn) vim.keymap.set("n", key, fn, { buffer = buf, silent = true }) end
  local function toggle(fold)
    local node = current_node()
    if not node then return end
    if node.kind == "external" then
      if fold == nil then provider_menu(node.target) end
    elseif node.kind == "resource" then
      if fold == nil then resource_actions(node.resource) end
    else
      if fold == nil then state.collapsed[node.key] = not state.collapsed[node.key]
      else state.collapsed[node.key] = fold end
      repaint()
    end
  end
  map("<CR>", function() toggle(nil) end)
  map("h", function() toggle(true) end)
  map("l", function()
    local node=current_node()
    if node and node.kind=="resource" then resource_actions(node.resource,"logs")
    else toggle(false) end
  end)
  map("i", function() local node=current_node(); if node then info(node) end end)
  map("x", function() M.cancel(true) end)
  for key, op in pairs({t="psql",n="native",b="dadbod",d="dbeaver",o="browser"}) do
    map(key, function()
      local node=current_node()
      if not node then return end
      if node.kind=="resource" then resource_actions(node.resource,op)
      elseif node.kind=="external" and (key=="t" or key=="o")
        and ((key=="o") == (node.target.spec.client=="browser")) then provider_menu(node.target,true) end
    end)
  end
  map("r", M.refresh)
  map("q", function() vim.cmd("close") end)
  repaint()
  M.refresh()
end

function M.database()
  choose_resource(function(r) return r.engine == "postgres" or r.engine == "clickhouse" end,
    resource_actions)
end
function M.query()
  choose_resource(function(r) return r.engine == "postgres" or r.engine == "clickhouse" end,
    query_editor)
end
function M.nats() choose_resource(function(r) return r.engine == "nats" end, resource_actions) end
function M.storage() choose_resource(function(r) return r.engine == "minio" end, resource_actions) end

function M.health()
  choose_environment(function(id)
    state.client:run({ "service", "list", "--env", id }, { admissions = true, main = id == "main" }, function(value, err)
      if err then notify(err); return end
      if value.environment_id and value.environment_id ~= id then notify("LOCAL_RECEIPT_IDENTITY_DRIFT"); return end
      show({ environment_id = id, operation = "service-list", local_only = true }, value)
    end)
  end)
end
local function choose_service(callback)
  choose_environment(function(id)
    state.client:run({ "service", "list", "--env", id }, { admissions = true, main = id == "main" }, function(value, err)
      if err then notify(err); return end
      if value.environment_id ~= id or value.status ~= "PASS" then notify(safe_code(value)); return end
      vim.ui.select(value.services or {}, { prompt = "DIT service | " .. id,
        format_item = function(s) return s.service .. " [" .. s.state .. "]" end },
        function(service) if service then callback(id, service.service) end end)
    end)
  end)
end

function M.logs(target)
  if not state.opts.log_policy or not state.opts.log_policy_sha256 then
    notify("SERVICE_LOG_REDACTION_POLICY_REQUIRED"); return
  end
  local function fetch(id, service)
    state.client:run({ "service", "logs", service, "--env", id,
      "--log-policy", state.opts.log_policy, "--log-policy-sha256", state.opts.log_policy_sha256 },
      { admissions = true }, function(value, err)
        if err then notify(err); return end
        if value.status ~= "BLOCKED" and value.environment_id ~= id then
          notify("LOCAL_RECEIPT_IDENTITY_DRIFT"); return
        end
        show({ environment_id = id, resource = service, operation = "structured-logs",
          local_only = true }, value)
      end)
  end
  if target and target.kind=="worktree" and target.service then
    fetch(target.environment_id,target.service)
  else choose_service(fetch) end
end

function M.service_health()
  choose_service(function(id, service)
    state.client:run({ "service", "health", service, "--env", id },
      { admissions = true, main = id == "main" }, function(value, err)
        if err then notify(err); return end
        if value.status ~= "BLOCKED" and value.environment_id ~= id then
          notify("LOCAL_RECEIPT_IDENTITY_DRIFT"); return
        end
        show({ environment_id = id, resource = service, operation = "container-healthcheck",
          local_only = true }, value)
      end)
  end)
end

function M.readiness()
  choose_resource(function(r) return r.generation ~= nil end,
    function(resource)
      state.client:run({ "service", "readiness", resource.connection_id, "--env", resource.environment_id },
        { admissions = resource.kind ~= "main", read = resource.kind ~= "main", main = resource.kind == "main",
          main_read = resource.kind == "main" }, function(value, err)
          if err then notify(err); return end
          if value.status == "PASS" and (value.connection_id ~= resource.connection_id
            or value.environment_id ~= resource.environment_id or value.generation ~= resource.generation) then
            notify("LOCAL_RECEIPT_IDENTITY_DRIFT"); return
          end
          show(context(resource, "engine-readiness"), value)
        end)
    end)
end
function M.compare()
  choose_resource(function(r) return r.engine == "postgres" or r.engine == "clickhouse" end,
    function(left)
      local right = {}
      for _, r in ipairs(state.resources) do
        if r.resource == left.resource and r.engine == left.engine
          and r.environment_id ~= left.environment_id then right[#right + 1] = r end
      end
      vim.ui.select(right, { prompt = "Compare with exact environment",
        format_item = function(r) return r.environment_id .. " | " .. r.resource end },
        function(other)
          if not other then return end
          state.client:run({ "db", "diff", left.resource, "--from", left.environment_id,
            "--to", other.environment_id, "--limit", "100" },
            { admissions = true, read = true }, function(value, err)
              if err then notify(err); return end
              show({ environment_id = left.environment_id, compare_to = other.environment_id,
                resource = left.resource, engine = left.engine, operation = "schema-diff",
                local_only = true }, value)
            end)
        end)
    end)
end
function M.dbeaver()
  if not state.opts.dbeaver_state_dir then notify("DBEAVER_STATE_REQUIRED"); return end
  vim.ui.select({ "Cancel", "Link managed DBeaver project" }, { prompt = "Open DBeaver?" },
    function(choice)
      if choice ~= "Link managed DBeaver project" then return end
      state.client:run({ "dbeaver", "link", "--state-dir", state.opts.dbeaver_state_dir,
        "--confirm-link" }, {}, function(value, err)
          if err then notify(err); return end
          if value.status ~= "PASS" then notify(safe_code(value)); return end
          vim.notify("DIT: DBeaver launch requested; link not yet verified")
        end)
    end)
end
local function codex_action(mode, selected_lines)
  if state.codex_cancel then notify("CODEX_BUSY"); return end
  local buf = vim.api.nvim_get_current_buf()
  local ok, bound = pcall(vim.api.nvim_buf_get_var, buf, "lw_infra_context")
  local function start(resource, op)
    if resource.environment_id == "main" or not resource.generation then
      notify("CODEX_WORKTREE_REQUIRED"); return
    end
    if not state.opts.admissions or not state.opts.codex_launch_file
      or not state.opts.codex_launch_sha256 then
      notify("CODEX_LOCAL_LAUNCH_APPROVAL_REQUIRED"); return
    end
    vim.ui.input({ prompt = "Codex question (no secrets or personal data): " }, function(question)
      if not question or question == "" or #question > 6000 then return end
      -- Only the number of selected lines, never their contents or SQL text.
      local request = vim.json.encode({
        mode = mode, connection_id = resource.connection_id, generation = resource.generation,
        operation = op, question = question, selected_lines = selected_lines or 0,
      })
      local target = context(resource, "codex-answer")
      state.codex_cancel = state.client:run({ "codex", "preview", "--env", resource.environment_id },
        { admissions = true, read = true, stdin = request }, function(plan, err)
          state.codex_cancel = nil
          if err then notify(err); return end
          if plan.status ~= "PASS" then notify(safe_code(plan)); return end
          if type(plan.prompt) ~= "string" or type(plan.confirmation_sha256) ~= "string"
            or #plan.confirmation_sha256 ~= 64 or not plan.context
            or plan.context.environment_id ~= resource.environment_id
            or plan.context.connection_id ~= resource.connection_id
            or plan.context.generation ~= resource.generation then
            notify("CODEX_PREVIEW_INVALID"); return
          end
          local lines = {
            "REVIEW EXACT PROMPT BEFORE SENDING",
            "Mode: " .. plan.sandbox, "Worktree: " .. plan.worktree,
            "Permission profile: " .. (plan.permission_profile or "unverified"),
            "A fresh local sandbox canary and separate sign-in are required before launch.", "",
          }
          vim.list_extend(lines, vim.split(plan.prompt, "\n", { plain = true }))
          local preview_buf = view.scratch("codex-preview", target, lines, false)
          vim.cmd("botright new")
          vim.api.nvim_win_set_buf(0, preview_buf)
          vim.keymap.set("n", "q", "<cmd>close<CR>", { buffer = preview_buf, silent = true })
          local submitted = false
          -- Let the developer read the whole preview, then explicitly press <CR>.
          vim.keymap.set("n", "<CR>", function()
            if submitted or state.codex_cancel then return end
            vim.ui.select({ "Cancel", mode == "develop" and "Send and allow source edits" or "Send read-only question" },
              { prompt = "Send reviewed prompt to Codex?" }, function(choice)
                if not choice or choice == "Cancel" or submitted or state.codex_cancel then return end
                submitted = true
                state.codex_cancel = state.client:run({
                  "codex", "ask", "--env", resource.environment_id,
                  "--confirm-sha256", plan.confirmation_sha256,
                  "--launch-file", state.opts.codex_launch_file,
                  "--launch-sha256", state.opts.codex_launch_sha256,
                }, { admissions = true, read = true, stdin = request, timeout_ms = 420000 },
                function(value, failure)
                  state.codex_cancel = nil
                  if failure then notify(failure); return end
                  if value.status ~= "PASS" then notify(safe_code(value)); return end
                  if not value.context or value.context.environment_id ~= target.environment_id
                    or value.context.connection_id ~= target.connection_id
                    or value.confirmation_sha256 ~= plan.confirmation_sha256
                    or type(value.answer) ~= "string" then notify("CODEX_ANSWER_INVALID"); return end
                  local answer = { "CODEX | " .. mode .. " | " .. target.environment_id,
                    "Agent report, not a verified test receipt.", "" }
                  for _, line in ipairs(vim.split(value.answer, "\n", { plain = true })) do
                    answer[#answer + 1] = line:gsub("[%c]", "?")
                  end
                  local result = view.scratch("codex-answer", target, answer, false)
                  vim.cmd("botright new")
                  vim.api.nvim_win_set_buf(0, result)
                  vim.bo[result].filetype = "markdown"
                  vim.keymap.set("n", "q", "<cmd>close<CR>", { buffer = result, silent = true })
                end)
              end)
          end, { buffer = preview_buf, silent = true, desc = "Confirm Codex prompt" })
          vim.notify("DIT: review preview, press Enter to send, q to cancel")
        end)
    end)
  end
  if ok and type(bound) == "table" and bound.connection_id then
    for _, r in ipairs(state.resources) do
      if r.connection_id == bound.connection_id and r.environment_id == bound.environment_id
        and r.generation == bound.generation then start(r, bound.operation); return end
    end
    notify("INSPECT_STALE_SELECTION_REFRESH_REQUIRED")
    return
  end
  choose_resource(function(r) return r.kind == "worktree" and r.generation ~= nil end,
    function(resource) start(resource, "resource") end)
end

function M.ask(opts)
  local count = opts and opts.range and opts.range > 0 and opts.line2 - opts.line1 + 1 or 0
  codex_action("ask", count)
end

function M.develop(opts)
  local count = opts and opts.range and opts.range > 0 and opts.line2 - opts.line1 + 1 or 0
  codex_action("develop", count)
end

function M.cancel(explorer_only)
  if explorer_only ~= true and state.codex_cancel then state.codex_cancel(); state.codex_cancel = nil end
  if state.cancel then state.cancel(); state.cancel = nil end
  if state.read_cancel then state.read_cancel(); state.read_cancel = nil end
  state.serial = state.serial + 1
  for _,r in ipairs(state.external or {}) do
    if r.busy then
      if r.cancel then r.cancel() end
      r.cancel,r.busy,r.status=nil,false,"UNCHECKED"
    end
  end
  state.loading,state.progress=false,nil
  repaint()
end

function M.statusline()
  local ok, value = pcall(vim.api.nvim_buf_get_var, 0, "lw_infra_context")
  return ok and ("DIT " .. value.environment_id .. " | RO") or ""
end

-- Dadbod has its own temporary query/result files. Keep this explicit adapter
-- on admitted synthetic fixtures until a separate ordinary-data storage review.
function M.dadbod_url(url)
  local env, cid, gen
  if type(url) == "string" then
    env, cid, gen = url:match("^dit://(wt%-[0-9a-f]+)/(dit%-[0-9a-f]+)/([0-9a-f]+)$")
  end
  assert(env and #env == 35 and #cid == 36 and #gen == 64, "DIT_DADBOD_URL_INVALID")
  return url, env, cid, gen
end

function M.dadbod_argv(values)
  assert(state.opts.dadbod == true and state.opts.admissions and state.opts.access_file
    and state.opts.approval_sha256, "DIT_DADBOD_EXPLICIT_SETUP_REQUIRED")
  local _, env, cid, gen = M.dadbod_url(values[1])
  local action = values[2]
  assert(action == "read" or action == "tables", "DIT_DADBOD_ACTION_INVALID")
  local selected = false
  for _, r in ipairs(state.resources) do
    if r.environment_id == env and r.connection_id == cid and r.generation == gen
      and r.kind == "worktree" and r.state == "RUNNING"
      and r.access_status == "PENDING_EXACT_CONTAINER_BINDING"
      and (r.engine == "postgres" or r.engine == "clickhouse") then selected = true; break end
  end
  assert(selected, "DIT_DADBOD_STALE_SELECTION_REFRESH_REQUIRED")
  -- No password, DSN, SQL, shell expression or mutable default environment.
  return { state.client.path, "dadbod", action, "--env", env, "--resource", cid,
    "--generation", gen, "--admissions", state.opts.admissions,
    "--access-file", state.opts.access_file, "--approval-sha256", state.opts.approval_sha256 }
end

local function register_dadbod()
  if vim.g.db_adapter_dit ~= nil and vim.g.db_adapter_dit ~= "LwInfraDit_" then
    notify("DIT_DADBOD_ADAPTER_CONFLICT"); return false
  end
  vim.cmd([[
function! LwInfraDit_canonicalize(url) abort
  return luaeval("({require('lw_infra').dadbod_url(_A)})[1]", a:url)
endfunction
function! LwInfraDit_filter(url) abort
  return luaeval("require('lw_infra').dadbod_argv(_A)", [a:url, 'read'])
endfunction
function! LwInfraDit_tables(url) abort
  return db#systemlist(luaeval("require('lw_infra').dadbod_argv(_A)", [a:url, 'tables']))
endfunction
]])
  vim.g.db_adapter_dit = "LwInfraDit_"
  return true
end

function M.dadbod(selected)
  if state.opts.dadbod ~= true or vim.fn.exists(":DB") ~= 2 then
    notify("DIT_DADBOD_EXPLICIT_SETUP_REQUIRED"); return
  end
  if not register_dadbod() then return end
  local function eligible(r)
    return r.kind == "worktree" and r.generation ~= nil and r.state == "RUNNING"
      and r.access_status == "PENDING_EXACT_CONTAINER_BINDING"
      and (r.engine == "postgres" or r.engine == "clickhouse")
  end
  local function open(resource)
    if not eligible(resource) or not vim.tbl_contains(state.resources, resource) then
      return notify("INSPECT_STALE_SELECTION_REFRESH_REQUIRED")
    end
    local url = "dit://" .. resource.environment_id .. "/" .. resource.connection_id
      .. "/" .. resource.generation
    local buf = query_editor(resource)
    vim.b[buf].db = url
    vim.w.db = url
    vim.notify("DIT Dadbod: synthetic read-only query via :DB; refresh after generation change")
  end
  if selected then return open(selected) end
  choose_resource(eligible, open)
end

function M.setup(opts)
  opts = opts or {}
  assert(vim.fn.has("nvim-0.10") == 1, "lw-infra requires Neovim 0.10+")
  opts.routes_file=opts.routes_file or vim.env.DIT_TEST_ROUTES_FILE
  opts.routes_sha256=opts.routes_sha256 or vim.env.DIT_TEST_ROUTES_SHA256
  opts.admissions=opts.admissions or vim.env.DIT_TEST_ADMISSIONS
  opts.access_file=opts.access_file or vim.env.DIT_TEST_ACCESS_FILE
  opts.approval_sha256=opts.approval_sha256 or vim.env.DIT_TEST_ACCESS_SHA256
  state.opts, state.client = opts, client_module.new(opts)
  vim.api.nvim_create_user_command("InfraClients", function()
    panel("Native CLI clients",cli.report())
  end,{})
  vim.api.nvim_create_user_command("InfraValidate", function()
    local external, dit, errors = discover()
    local lines={"DIT: "..(dit.name or (next(dit) and "default" or "off")),
      "Other services: "..#(external or {}),"","Configuration only. Connections were not tested."}
    for _,root in ipairs(state.opts.project_roots or {}) do lines[#lines+1]=root.."/.infra.yaml" end
    vim.list_extend(lines,errors)
    panel(#errors==0 and "Infrastructure config OK" or "Infrastructure config errors",lines)
  end, {force=true})
  terminal.setup(opts.terminal)
  local function toggle_db(full)
    if terminal.toggle("psql", full) == false then
      choose_resource(main_postgres, function(r) psql(r.resource, r, full) end)
    end
  end
  local commands = {
    InfraPsqlToggle = function() toggle_db(false) end,
    InfraPsqlFull = function() toggle_db(true) end,
    InfraPsqlClose = terminal.close,
    InfraCodex = function() terminal.toggle("codex",false) end,
    InfraCodexFull = function() terminal.toggle("codex",true) end,
    InfraOpen = M.open, InfraRefresh = M.refresh, InfraEnv = M.environment,
    InfraDatabase = M.database, InfraQuery = M.query, InfraRun = M.run_query,
    InfraNats = M.nats, InfraStorage = M.storage, InfraHealth = M.health,
    InfraLogs = M.logs, InfraCompare = M.compare, InfraDBeaver = M.dbeaver,
    InfraServiceHealth = M.service_health, InfraReadiness = M.readiness,
    InfraDadbod = function() M.dadbod() end,
    InfraCancel = M.cancel,
  }
  for name, fn in pairs(commands) do
    vim.api.nvim_create_user_command(name, fn, { force = true })
  end
  vim.api.nvim_create_user_command("InfraAsk", M.ask, { force = true, range = true })
  vim.api.nvim_create_user_command("InfraDevelop", M.develop, { force = true, range = true })
  vim.api.nvim_create_user_command("InfraPsql", function(command)
    if command.args ~= "" then psql(command.args); return end
    choose_resource(main_postgres, function(r) psql(r.resource, r) end)
  end, { force = true, nargs = "?" })
  if opts.mappings then
    local prefix = opts.codex_prefix
    if prefix == nil then prefix = "c" end
    if prefix then
      assert(type(prefix) == "string" and prefix:match("^[a-zA-Z]$"), "invalid codex_prefix")
      local group = "<leader>" .. prefix
      if prefix ~= "i" and vim.fn.mapcheck(group, "n") == "" then
        vim.keymap.set("n", group .. prefix, "<cmd>InfraCodex<CR>", { desc = "Codex CLI" })
        if prefix ~= "f" and vim.fn.maparg(group .. "f", "n") == "" then
          vim.keymap.set("n", group .. "f", "<cmd>InfraCodexFull<CR>", { desc = "Codex fullscreen" })
        end
      end
    end
    for key, name in pairs({ i = "InfraOpen", r = "InfraRefresh", e = "InfraEnv",
      d = "InfraDatabase", Q = "InfraQuery", t = "InfraPsqlToggle", f = "InfraPsqlFull", q = "InfraPsqlClose", n = "InfraNats", s = "InfraStorage",
      h = "InfraHealth", l = "InfraLogs", c = "InfraCompare", b = "InfraDBeaver",
      a = "InfraAsk", w = "InfraDevelop" }) do
      local lhs = (opts.shortcuts or {})[name] or ("<leader>i" .. key)
      if lhs ~= "" and vim.fn.maparg(lhs, "n") == "" then
        vim.keymap.set("n", lhs, "<cmd>" .. name .. "<CR>", { desc = name })
      end
    end
  end
end

return M
