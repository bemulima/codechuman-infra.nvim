vim.opt.rtp:prepend(vim.fn.getcwd())
local cli=require("lw_infra.cli")
local terminal=require("lw_infra.terminal")
vim.fn.executable=function() return 0 end
vim.fn.exepath=function(name) return name=="mc" and "/opt/bin/mc" or "" end
local lines=table.concat(cli.report(),"\n")
assert(lines:find("clickhouse%-client  MISSING") and lines:find("tt  MISSING"))
assert(lines:find("nats  MISSING") and lines:find("/opt/bin/mc"))
local r={id="fixture/local/storage",env="local",provider="direct",spec={type="minio",client="mc"},
  profile={host="127.0.0.1",port=19888,mc_alias="reader",mc_dir="/fixture"}}
local calls=0
terminal.start=function(kind,args,job)
  calls=calls+1
  assert(kind=="mc" and job.clear_env)
  assert(vim.deep_equal(args,{"/opt/bin/mc","--config-dir","/fixture","ls","reader/"}))
  return 42
end
vim.fn.readfile=function() return {'{"aliases":{"reader":{"url":"http://127.0.0.1:19888"}}}'} end
assert(cli.buckets(r)=="REACHABLE")
r.profile.port=19000
assert(cli.buckets(r)=="MC_ALIAS_MISMATCH")
r.profile.mc_alias="--help"
assert(cli.buckets(r)=="INVALID_PROFILE")
r.provider="dit"
assert(not cli.reader(r) and calls==1)
print("Native CLI fixtures PASS")
local client={path="/bin/lw",opts={}}
local row={kind="main",environment_id="main",engine="nats",generation="pin",
           connection_id="id",state="RUNNING",access_status="PENDING_MAIN_READONLY_BINDING"}
assert(cli.console(client,row))
client.opts={main_access_file="/main",main_access_sha256="hash"}
local main=cli.console(client,row)
assert(vim.tbl_contains(main,"/main") and vim.tbl_contains(main,"console"))
row.kind,row.environment_id="worktree","wt-fixture"
assert(cli.console(client,row))
client.opts.admissions="/admissions"
client.opts.main_authority_file="/authority"
client.opts.main_authority_sha256="mpin"
client.opts.access_file="/test"
client.opts.approval_sha256="testpin"
local test=cli.console(client,row)
assert(not vim.tbl_contains(test,"/main") and vim.tbl_contains(test,"/test"))
assert(vim.tbl_contains(test,"wt-fixture") and vim.tbl_contains(test,"pin"))
row.access_status="BLOCKED_AUTHORITY"
assert(not cli.console(client,row))
row.access_status="PENDING_READONLY_BINDING"
for _,engine in ipairs({"tarantool","clickhouse","nats","minio"}) do
  row.engine=engine
  assert(cli.label(engine))
  for _,kind in ipairs({"main","worktree"}) do
    row.kind=kind
    row.environment_id=kind=="main" and "main" or "wt-fixture"
    local argv=assert(cli.console(client,row,true))
    assert(vim.tbl_contains(argv,"--native"))
    assert(vim.tbl_contains(argv,"/admissions") == (kind=="worktree"))
    assert(vim.tbl_contains(argv,"/authority") == (kind=="main"))
    assert(vim.tbl_contains(argv,kind=="main" and "/main" or "/test"))
    assert(not vim.tbl_contains(argv,kind=="main" and "/test" or "/main"))
    assert(not vim.tbl_contains(cli.console(client,row),"--native"))
  end
end
