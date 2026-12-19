vim.opt.rtp:prepend(vim.fn.getcwd())
local browser=require("lw_infra.browser")
local opened, request, probe, result
local client={run=function(_,args,opts,cb)
  assert(args[2]=="web" and args[4]=="test" and opts.main and opts.admissions)
  request=cb
end}
vim.system=function(args,opts,cb)
  assert(args[2]=="-q" and opts.clear_env and args[#args]=="http://127.0.0.1:19001/")
  probe=cb
  return {kill=function() end}
end
vim.ui.open=function(url) opened=url; return {} end
local r={environment_id="test",connection_id="id",generation="pin",engine="minio"}
local function run(fields)
  opened,probe,result=nil,nil,nil
  local cancel=browser.open(client,r,function(err) result=err or "PASS" end)
  request(vim.tbl_extend("force",r,{schema="dit-web.v1",port=19001},fields or {}),nil,0)
  return cancel
end
run({environment_id="main"})
assert(result=="WEB_REFRESH_REQUIRED" and not probe)
run({port="19001/?token"})
assert(result=="WEB_INVALID_PORT" and not probe)
for _, response in ipairs({"302 text/html","200 application/xml","200 text/html; charset=utf-8"}) do
  run()
  probe({code=0,stdout=response})
  assert(vim.wait(500,function() return result~=nil end))
  if response:find("charset") then
    assert(result=="PASS" and opened=="http://127.0.0.1:19001/")
  else assert(result=="WEB_HTML_UNAVAILABLE" and not opened) end
end
local cancel=run()
cancel()
probe({code=0,stdout="200 text/html"})
vim.wait(20)
assert(not opened and not result)
print("Browser fixtures PASS")
