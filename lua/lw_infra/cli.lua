-- Discovery is passive. Only a trusted external profile can opt in to mc.
local M = {}
local clients = {
  clickhouse={"clickhouse-client","https://clickhouse.com/docs/interfaces/cli","tables and columns"},
  tarantool={"tt","https://www.tarantool.io/en/doc/latest/tooling/tt_cli/","spaces and format"},
  nats={"nats","https://github.com/nats-io/natscli","stream and consumer metadata"},
  minio={"mc","https://github.com/minio/mc","bucket names"},
}

function M.report(engine)
  local lines={"Executable discovery only. Server permissions are checked separately."}
  for _, key in ipairs({"clickhouse","tarantool","nats","minio"}) do
    if not engine or key==engine then
      local spec=clients[key]
      local path=vim.fn.exepath(spec[1])
      if path=="" and spec[1]=="clickhouse-client" then
        local local_exe=vim.fn.expand("~/.local/bin/clickhouse-client")
        if vim.fn.executable(local_exe)==1 then path=local_exe end
      end
      table.insert(lines,"")
      table.insert(lines,spec[1].."  "..(path=="" and "MISSING" or path))
      table.insert(lines,"Scope: "..spec[3])
      if path=="" then table.insert(lines,"Install: "..spec[2]) end
    end
  end
  if engine then
    table.insert(lines,"DIT: t opens the approved metadata console. Native sessions are separate.")
  end
  return lines
end

function M.supported(engine) return clients[engine]~=nil end

function M.reader(r)
  return r.provider=="direct" and r.spec.type=="minio" and r.spec.client=="mc"
    and r.profile and r.profile.mc_dir and r.profile.mc_alias
end

function M.buckets(r)
  local p=r.profile
  if not M.reader(r) or type(p.mc_dir)~="string" or p.mc_dir:sub(1,1)~="/"
      or type(p.mc_alias)~="string" or not p.mc_alias:match("^[a-zA-Z][a-zA-Z0-9_-]*$")
      or p.host~="127.0.0.1" or p.port%1~=0 then return "INVALID_PROFILE" end
  local exe=vim.fn.exepath("mc")
  if exe=="" then return "MC_MISSING" end
  -- Never send an alias to an endpoint other than the one just probed.
  local ok,url=pcall(function()
    local config=vim.json.decode(table.concat(vim.fn.readfile(p.mc_dir.."/config.json"),"\n"))
    return config.aliases[p.mc_alias].url
  end)
  local expected="http://127.0.0.1:"..p.port
  if not ok or (url~=expected and url~=expected.."/") then return "MC_ALIAS_MISMATCH" end
  local buf=require("lw_infra.terminal").start("mc",
    {exe,"--config-dir",p.mc_dir,"ls",p.mc_alias.."/"},
    {clear_env=true,env={HOME=vim.env.HOME,TERM=vim.env.TERM,MC_DISABLE_PAGER="1"}},
    {environment_id=r.env,resource=r.id,operation="buckets",local_only=true})
  return buf and "REACHABLE" or "CLIENT_FAILED"
end
function M.label(engine)
  return clients[engine][1]
end
function M.console(client,r,native)
  local opts=client.opts
  if not client.path then return nil,"LW_UNAVAILABLE" end
  if not M.supported(r.engine) or not r.generation or r.state~="RUNNING"
      or r.access_status:match("^BLOCKED") then return nil,"REFRESH_REQUIRED" end
  local argv={client.path}
  local function arg(flag,val) vim.list_extend(argv,{flag,val}) end
  if r.kind=="main" and opts.main_authority_file and opts.main_authority_sha256 then
    arg("--main-authority-file",opts.main_authority_file)
    arg("--main-authority-sha256",opts.main_authority_sha256)
  end
  if r.kind=="main" then
    if (not opts.main_access_file) ~= (not opts.main_access_sha256) then
      return nil,"MAIN_ENGINE_ACCESS_REQUIRED"
    end
    if opts.main_access_file then
      arg("--main-access-file",opts.main_access_file)
      arg("--main-access-sha256",opts.main_access_sha256)
    end
  elseif (not opts.access_file) ~= (not opts.approval_sha256) then
    return nil,"TEST_ADMISSION_AND_ACCESS_REQUIRED"
  end
  vim.list_extend(argv,{"inspect","console","--env",r.environment_id,"--connection",r.connection_id,
    "--generation",r.generation,"--engine",r.engine})
  if native then table.insert(argv,"--native") end
  if r.kind=="worktree" and opts.admissions then arg("--admissions",opts.admissions) end
  if r.kind=="worktree" and opts.access_file then
    arg("--access-file",opts.access_file)
    arg("--approval-sha256",opts.approval_sha256)
  end
  return argv
end
return M
