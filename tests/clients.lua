vim.opt.rtp:prepend(vim.fn.getcwd())
local cli=require("lw_infra.cli")
local terminal=require("lw_infra.terminal")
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
