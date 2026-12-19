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
      table.insert(lines,"")
      table.insert(lines,spec[1].."  "..(path=="" and "MISSING" or path))
      table.insert(lines,"Scope: "..spec[3])
      if path=="" then table.insert(lines,"Install: "..spec[2]) end
    end
  end
  if engine then
    table.insert(lines,"DIT: native launch unavailable. Use approved metadata actions.")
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
return M
