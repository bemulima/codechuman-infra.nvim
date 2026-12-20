-- DIT controls its own credentials and exact generations. Other providers never
-- receive DIT IDs or access pins. Remote destinations live in trusted Lua only.
local M = {}
local function sorted(t)
  local keys = vim.tbl_keys(t)
  table.sort(keys)
  return keys
end

function M.discover(projects, opts)
  local out, dit = {}, {}
  for _, project in ipairs(projects) do
    for _, env in ipairs(sorted(project.environments)) do
      local e = project.environments[env]
      if e.provider == "dit" then
        if next(dit) and dit.file ~= project.file then return nil, project.file .. ":1: only one DIT registry is allowed" end
        dit.file, dit.name, dit[e.registry] = project.file, project.name, true
      else
        for _, name in ipairs(sorted(e.services)) do
          local s = e.services[name]
          local id = table.concat({project.name, env, name}, "/")
          local profile = (opts.connections or {})[id]
          if profile and (profile.provider ~= e.provider or profile.file ~= project.file
              or profile.type ~= s.type) then profile = nil end
          out[#out+1] = { id=id, file=project.file, provider=e.provider, env=env, service=name,
            project=project.name, compose=e.project, spec=s, profile=profile, status="UNCHECKED" }
        end
      end
    end
  end
  return out, dit
end

function M.registry(client, dit, callback)
  return client:run({ "registry", "list", "--service-profile" }, { admissions=true, main=true }, function(value, err)
    if err then return callback(nil, err) end
    if value and value.status=="BLOCKED" and type(value.code)=="string" and value.code:match("^[A-Z0-9_]+$") then
      local hint=value.code=="DIT_INSTALL_SOURCE_DRIFT" and " · make dit-update dit-check" or " · r to retry"
      return callback(nil,value.code..hint)
    end
    local rows, problem = require("lw_infra.view").resources(value)
    if not rows then return callback(nil, problem) end
    callback(vim.tbl_filter(function(row)
      return (row.kind == "main" and dit.main) or (row.kind == "worktree" and dit.worktrees)
    end, rows))
  end)
end

local function run(argv, done)
  local ok, proc = pcall(vim.system, argv, { text=true, timeout=6000, cwd="/", stdin=false }, function(res)
    vim.schedule(function()
      if res.code ~= 0 or #(res.stdout or "") > 262144 then return done(nil, "UNAVAILABLE") end
      done(vim.trim(res.stdout))
    end)
  end)
  if not ok then done(nil, "CLIENT_UNAVAILABLE"); return end
  return function() pcall(function() proc:kill(15) end) end
end

local function docker(r, cb)
  local argv = {"docker"}
  if r.profile and r.profile.context then vim.list_extend(argv, {"--context",r.profile.context}) end
  vim.list_extend(argv, {"ps","--all","--no-trunc","--format",
    '{{.ID}}|{{.Names}}|{{.State}}|{{.Label "com.docker.compose.project"}}|{{.Label "com.docker.compose.service"}}'})
  if r.compose then
    vim.list_extend(argv, {"--filter","label=com.docker.compose.project=" .. r.compose,
      "--filter","label=com.docker.compose.service=" .. r.spec.container})
  else
    vim.list_extend(argv, {"--filter","name=" .. r.spec.container})
  end
  return run(argv, function(text, err)
    if err then return cb(err) end
    local match
    for line in text:gmatch("[^\n]+") do
      local id, name, status, project, service = line:match("^(%x+)|([^|]+)|(%a+)|([^|]*)|([^|]*)$")
      if id and #id == 64 and ((r.compose and project == r.compose and service == r.spec.container)
          or (not r.compose and name == r.spec.container)) then
        if project == "learning-workspace-local" then return cb("DIT_REQUIRED") end
        if match then return cb("AMBIGUOUS") end
        match = {status:upper(),id}
      end
    end
    if not match then return cb("MISSING") end
    cb(match[1], match[2])
  end)
end

local function direct(r, cb)
  local p = r.profile
  if not p then return cb("PROFILE_REQUIRED") end
  if type(p.host) ~= "string" or type(p.port) ~= "number" or p.port%1 ~= 0 or p.port < 1 or p.port > 65535 then
    return cb("INVALID_PROFILE")
  end
  local uv = vim.uv or vim.loop
  local sock, timer, finished = uv.new_tcp(), uv.new_timer(), false
  local function finish(status)
    if finished then return end
    finished = true
    timer:stop(); timer:close(); sock:close()
    if status then vim.schedule(function() cb(status, p.host .. ":" .. p.port) end) end
  end
  timer:start(4000, 0, function() finish("UNAVAILABLE") end)
  local ok, req = pcall(sock.connect, sock, p.host, p.port, function(err)
    finish(err and "UNAVAILABLE" or "REACHABLE")
  end)
  if not ok or not req then finish("INVALID_PROFILE") end
  return function() finish(nil) end
end

local function ssh(r, cb)
  local p = r.profile
  if not p or type(p.alias) ~= "string" or not p.alias:match("^[%w][%w_.-]*$") then return cb("PROFILE_REQUIRED") end
  return run({"ssh","-T","-o","BatchMode=yes","-o","StrictHostKeyChecking=yes","-o","ClearAllForwardings=yes",
    "-o","ForwardAgent=no","-o","ConnectTimeout=4",p.alias,"true"}, function(_, err)
    cb(err or "SSH_READY",p.alias)
  end)
end

local function kube(r, cb)
  local p = r.profile
  if not p or not p.context or not p.namespace or not p.service then return cb("PROFILE_REQUIRED") end
  return run({"kubectl","--context",p.context,"--namespace",p.namespace,"--request-timeout=4s",
    "get","service",p.service,"-o","jsonpath={.metadata.uid}"}, function(uid, err)
    if err or not uid:match("^[%w-]+$") then return cb(err or "MISSING") end
    cb("SERVICE_FOUND",uid)
  end)
end

local probes = { docker=docker, ["docker-compose"]=docker, direct=direct, ssh=ssh, kubernetes=kube }
local ready = { RUNNING=true, REACHABLE=true, SSH_READY=true, SERVICE_FOUND=true }

local cli=require("lw_infra.cli")
local function local_browser(r)
  return r.provider=="direct" and r.spec.client=="browser" and r.profile
    and r.profile.host=="127.0.0.1" and r.profile.web_ui==true
end

function M.actions(r)
  local actions = {"Connection information","Check status"}
  if cli.reader(r) and ready[r.status] and r.identity then
    actions[3]="List buckets (mc)"
  elseif local_browser(r) and ready[r.status] and r.identity then
    actions[3] = "Open Web UI"
  elseif r.profile and type(r.profile.open) == "function" and ready[r.status] and r.identity then
    actions[#actions+1] = "Open " .. r.spec.client
  end
  return actions
end

function M.check(r, done)
  return probes[r.provider](r, done)
end

function M.open(r, done, current)
  if not M.actions(r)[3] then return done("UNAVAILABLE") end
  local expected = r.identity
  local stop
  local cancel = M.check(r, function(status, identity)
    if current and not current() then return end
    if not ready[status] or identity ~= expected then return done("STALE_TARGET") end
    if cli.reader(r) then return done(cli.buckets(r),identity) end
    if local_browser(r) then
      stop = require("lw_infra.browser").local_ui(r.profile.port,function(err)
        done(err or status,identity)
      end)
      return
    end
    local ok = pcall(r.profile.open, identity, r.id)
    done(ok and status or "CLIENT_FAILED",identity)
  end)
  return function()
    if stop then stop() elseif cancel then cancel() end
  end
end
return M
