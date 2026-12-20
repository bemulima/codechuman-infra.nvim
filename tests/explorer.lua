vim.opt.rtp:prepend(vim.fn.getcwd())
local view = require("lw_infra.view")
local r = {environment_id="main",kind="main",engine="postgres",resource="user",state="RUNNING",
  access_status="PENDING_MAIN_READONLY_BINDING",connection_id="dit-"..string.rep("a",32),
  project="learning-workspace-local",generation=string.rep("b",64)}
local mail = vim.tbl_extend("force",r,{engine="mailpit",resource="mail",connection_id="dit-"..string.rep("c",32)})
local response={schema="dit-registry.v1",resources={r,mail}}
local pending, cancelled, progress
require("lw_infra.client").new=function()
  return {path="/bin/echo",run=function(_,_,opts,cb)
    progress=opts.progress
    pending=cb
    return function() cancelled=true end
  end}
end
local ui=require("lw_infra")
ui.setup({})
local function text() return table.concat(vim.api.nvim_buf_get_lines(0,0,-1,false),"\n") end
local function press(k) vim.fn.maparg(k,"n",false,true).callback() end
local function focus(label)
  for i,s in ipairs(vim.api.nvim_buf_get_lines(0,0,-1,false)) do
    if s:find(label,1,true) then vim.api.nvim_win_set_cursor(0,{i,0}); return end
  end
  error(text())
end
ui.open()
assert(text():find("Loading registry"))
pending(response)
assert(text():find("Learning Platform") and not text():find("PENDING_MAIN"))
assert(text():find("● Mailpit / mail"))
focus("● Mailpit / mail")
vim.ui.select=function(actions,_,cb)
  assert(actions[1][2]=="browser")
  cb(actions[1])
end
press("<CR>")
assert(text():find("Checking mailpit"))
pending({schema="dit-error.v1",code="WEB_PORT_UNAVAILABLE"},nil,2)
assert(text():find("8025/tcp"))
vim.cmd("close")
focus("Tools")
press("h")
assert(not text():find("● Mailpit"))
focus("● user")
press("r")
pending(response)
assert(not text():find("● Mailpit") and vim.api.nvim_get_current_line():find("● user"),text())
assert(text():find("d DBeaver",1,true))
local confirmed = false
vim.ui.select=function(items,opts,cb)
  assert(opts.prompt=="main / user" and items[2]=="Open DBeaver")
  confirmed=true
  cb("Cancel",1)
end
press("d")
assert(confirmed)
vim.ui.select=function(items,_,cb) cb(items[2],2) end
press("d")
assert(text():find("Checking DBeaver broker"))
progress("ROLE 7")
assert(text():find("Role 7/16"))
vim.ui.select=function() error("duplicate confirmation") end
press("d")
progress("TLS 2")
assert(text():find("TLS 2/2"))
progress("OPEN")
assert(text():find("Checking selected route"))
pending({schema="dit-error.v1",code="DBEAVER_KEYCHAIN_REPAIR_REQUIRED"},nil,2)
assert(text():find("make dit-dbeaver-repair",1,true),text())
vim.cmd("close")
press("i")
assert(text():find(r.access_status))
vim.cmd("close")
vim.ui.select=function(actions,_,cb)
  assert(actions[1][2]=="psql")
  assert(vim.iter(actions):any(function(a) return a[2]=="dbeaver" end))
  cb(actions[2])
end
press("<CR>")
assert(text():find("Loading user"))
press("x")
assert(cancelled and not text():find("Loading user"))
pending({status="PASS"})
assert(text():find("Learning Platform"))
press("r")
pending({status="BLOCKED",code="DIT_INSTALL_SOURCE_DRIFT"})
assert(text():find("make dit%-update"))
local result=view.result_lines(r,{status="PASS",sections={tables={columns={"name"},rows={},complete=true}}})
assert(table.concat(result," "):find("InfraPsql user"))
print("Explorer fixtures PASS")
vim.cmd("qa!")
