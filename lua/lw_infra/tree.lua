local M = {}
local categories = {
  postgres="PostgreSQL", clickhouse="ClickHouse", tarantool="Tarantool", mysql="MySQL",
  manticore="Manticore", redis="Redis", nats="Messaging", minio="Storage",
  mailpit="Tools", grafana="Tools", rabbitmq="Messaging",
}
local function service(engine,name)
  local names={nats="NATS", minio="MinIO", mailpit="Mailpit", grafana="Grafana", rabbitmq="RabbitMQ"}
  local display=names[engine]
  if not display then return name end
  if name:lower()==display:lower() then return display end
  return display.." / "..name
end

local function title(s)
  return (s:gsub("[-_]", " "):gsub("%f[%a]%a", string.upper))
end

local function group(parent, key, label)
  if not parent.groups[key] then
    parent.groups[key] = {key=parent.key.."/"..key, label=label, groups={}, leaves={}}
  end
  return parent.groups[key]
end

local function add(root, project, id, label, engine, node)
  local p = group(root, project, title(project))
  local env = group(p, id, label)
  local category = categories[engine] or engine
  local g = group(env, category, category)
  g.leaves[#g.leaves+1] = node
end

function M.render(resources, filter, collapsed, opts)
  opts = opts or {}
  local root = {key="",groups={},leaves={}}
  local show_postgres = false
  for _, r in ipairs(resources) do
    if not filter or filter == r.environment_id then
      local label = "MAIN"
      if r.kind == "worktree" then
        local epic = r.project:match("([a-z]+%-%d+)")
        label = "TEST / " .. (epic and epic:upper() or r.project) .. " · " .. r.environment_id:sub(4,9)
      end
      local access = r.access_status:match("^BLOCKED") and "blocked" or "check on open"
      if r.engine == "postgres" and r.state == "RUNNING" and r.generation and access ~= "blocked" then
        show_postgres = true
      end
      add(root, opts.name or "learning-platform", r.environment_id, label, r.engine,
        {kind="resource",resource=r,key=r.connection_id,environment_id=r.environment_id,
         name=service(r.engine,r.resource), state=r.state, badge=access})
    end
  end
  for _, r in ipairs(opts.external or {}) do
    if not filter then
      add(root, r.project, r.env, r.env, r.spec.type,
        {kind="external",key=r.id,target=r,name=service(r.spec.type,r.service),state=r.status,badge=r.status:lower()})
    end
  end
  local lines, nodes, marks = {}, {}, {}
  local function line(s,node,hl)
    lines[#lines+1] = s
    nodes[#lines] = node
    if hl then marks[#marks+1] = {#lines-1,0,#s,hl} end
  end
  line("Infrastructure",nil,"Title")
  line("Enter actions  t terminal  n CLI  o Web",nil,"Comment")
  if show_postgres then
    line("PostgreSQL: d DBeaver  b Dadbod",nil,"Comment")
  end
  line("i info  h/l fold  r refresh",nil,"Comment")
  line(opts.progress or "● running   ○ offline   · unchecked",nil,opts.progress and "DiagnosticInfo" or "Comment")
  for _, err in ipairs(opts.errors or {}) do line("! "..err,nil,"DiagnosticError") end
  local function visit(parent,depth)
    local keys = vim.tbl_keys(parent.groups)
    table.sort(keys,function(a,b)
      if depth==2 and (a=="PostgreSQL" or b=="PostgreSQL") then return a=="PostgreSQL" and a~=b end
      return a<b
    end)
    local pad = string.rep("  ",depth)
    for _, key in ipairs(keys) do
      local g = parent.groups[key]
      local suffix = #g.leaves>0 and (" ("..#g.leaves..")") or ""
      if depth==0 then line("") end
      line(pad..(collapsed[g.key] and "▸ " or "▾ ")..g.label..suffix,
        {kind="group",key=g.key},({"Title","Special","Directory"})[depth+1])
      if not collapsed[g.key] then visit(g,depth+1) end
    end
    for _, node in ipairs(parent.leaves) do
      local up = vim.tbl_contains({"RUNNING","REACHABLE","SSH_READY","SERVICE_FOUND"}, node.state)
      local unknown = node.state=="UNCHECKED" or node.state=="CHECKING"
      local icon = up and "●" or unknown and "·" or "○"
      local left = pad..icon.." "..node.name
      local badge = node.badge
      if node.kind=="resource" and not up then badge = node.state:lower() end
      local width = opts.width or 52
      left = vim.fn.strcharpart(left,0,math.max(12,width-#badge-3))
      local text = left..string.rep(" ",math.max(1,width-vim.fn.strdisplaywidth(left)-#badge-2))..badge
      line(text,node)
      marks[#marks+1] = {#lines-1,#pad,#pad+#icon,up and "DiagnosticOk" or unknown and "Comment" or "DiagnosticWarn"}
      marks[#marks+1] = {#lines-1,#text-#badge,#text,badge=="blocked" and "DiagnosticWarn" or "Comment"}
    end
  end
  visit(root,0)
  if not next(root.groups) and not opts.progress then line("No resources · r to retry",nil,"Comment") end
  return lines,nodes,marks
end
return M
