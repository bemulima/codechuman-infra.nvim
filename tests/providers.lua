vim.opt.rtp:prepend(vim.fn.getcwd())
local cfg = require("lw_infra.config")
local providers = require("lw_infra.providers")
local base = vim.fn.getcwd() .. "/examples/"
local projects, errors = cfg.load({base.."learning-platform",base.."compose",base.."compose/."})
assert(#errors == 0 and #projects == 2)
local rows, dit = providers.discover(projects,{})
assert(#rows == 2 and dit.main and dit.worktrees)
assert(rows[1].id == "library/local/catalog")
local yaml = table.concat(vim.fn.readfile("examples/compose/.infra.yaml"),"\n")
local function rejects(data, line)
  local ok, err = pcall(cfg.parse,data,"fixture")
  assert(not ok and err:find("fixture:" .. line .. ":",1,true),tostring(err))
end
rejects(yaml:gsub("version: 1","version: 2"),1)
rejects(yaml:gsub("library%-dev","learning-workspace-local"),6)
rejects(yaml:gsub("database: catalog","password: secret"),11)
rejects(yaml:gsub("database: catalog","type: postgres"),11)
rejects(yaml:gsub("client: psql","client: tt"),12)
rejects(yaml:gsub("db\n","$(id)\n"),10)
rejects(yaml:gsub("docker%-compose","shell"),5)
rejects(yaml:gsub("name: library","name: &alias"),2)
rejects(yaml:gsub("  local:","      local:"),4)
local filtered
providers.registry({run=function(_,_,_,cb)
  local function row(kind,id,ch)
    return {kind=kind, environment_id=id, connection_id="dit-"..string.rep(ch,32),
      resource="auth",engine="postgres",state="RUNNING",project="example",
      access_status="PENDING_MAIN_READONLY_BINDING",generation=string.rep("c",64)}
  end
  cb({schema="dit-registry.v1",resources={row("main","main","a"),row("worktree","wt-"..string.rep("b",32),"b")}})
end}, {main=true}, function(value) filtered=value end)
assert(#filtered==1 and filtered[1].kind=="main")
local old = vim.system
local calls, response, exit = {}, "", 0
vim.system = function(cmd, opts, cb)
  assert(opts.cwd == "/" and type(cmd) == "table")
  calls[#calls+1] = cmd
  cb({code=exit,stdout=response})
end
local function check(r, expected, open)
  local status
  local fn = open and providers.open or providers.check
  fn(r,function(s, identity) status,r.status,r.identity = s,s,identity end)
  assert(vim.wait(500, function() return status ~= nil end))
  assert(status == expected, tostring(status) .. " expected " .. expected)
end
local id = string.rep("a",64)
local db = rows[1]
local found = id .. "|library-db-1|running|library-dev|db"
response = found
check(db,"RUNNING")
assert(db.identity == id and #providers.actions(db) == 2)
local opened
db.profile = {open=function(identity) opened=identity end}
check(db,"RUNNING",true)
assert(opened == id)
opened=nil
response = found:gsub(id,string.rep("b",64))
check(db,"STALE_TARGET",true)
assert(not opened)
response = found .. "\n" .. found
check(db,"AMBIGUOUS")
response = found:gsub("library%-dev","wrong")
check(db,"MISSING")
exit=1
check(db,"UNAVAILABLE")
exit=0
db.provider,db.compose,db.spec.container="docker",nil,"library-db-1"
check(db,"RUNNING")
response = found:gsub("library%-dev","learning-workspace-local")
check(db,"DIT_REQUIRED")
db.provider,db.profile="ssh",nil
check(db,"PROFILE_REQUIRED")
db.profile={alias="trusted"}
check(db,"SSH_READY")
assert(calls[#calls][1]=="ssh" and calls[#calls][#calls[#calls]]=="true")
db.provider,db.profile="kubernetes",{service="catalog",namespace="dev",context="test"}
response="abc-de"
check(db,"SERVICE_FOUND")
assert(calls[#calls][1]=="kubectl")
db.provider,db.profile="direct",{}
check(db,"INVALID_PROFILE")
db.profile={host="127.0.0.1",port=99999}
check(db,"INVALID_PROFILE")
db.profile={host="127.0.0.1",port=5432.5}
check(db,"INVALID_PROFILE")
local ui = require("lw_infra")
ui.setup({project_roots={base.."compose"}})
vim.cmd("InfraValidate")
assert(vim.api.nvim_buf_get_lines(0,0,1,false)[1]=="Infrastructure config OK")
vim.cmd("close")
local n=#calls
ui.open()
assert(#calls==n)
local tree = table.concat(vim.api.nvim_buf_get_lines(0,0,-1,false)," ")
for _,label in ipairs({"Library","local","PostgreSQL (1)","catalog","Tools (1)","mail"}) do
  assert(tree:find(label,1,true),tree)
end
vim.system=old
print("Provider fixtures PASS")
vim.cmd("qa!")
