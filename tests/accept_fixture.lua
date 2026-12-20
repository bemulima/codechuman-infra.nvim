-- Exercise the same isolated session as make dit-accept, without a personal init.
vim.opt.rtp:prepend(vim.fn.getcwd())
local function row(kind,env,project,ch)
  return {kind=kind,environment_id=env,connection_id="dit-"..string.rep(ch,32),resource="user",
    project=project,database="lw_user",engine="postgres",generation=string.rep(ch,64),state="RUNNING",
    access_status=kind=="main" and "PENDING_MAIN_READONLY_BINDING" or "PENDING_EXACT_CONTAINER_BINDING"}
end
local registry={schema="dit-registry.v1",resources={
  row("main","main","learning-workspace-local","a"),row("worktree","wt-"..string.rep("b",32),"dit-78","b")}}
local seen={}
require("lw_infra.client").new=function()
  return {run=function(_,args,flags,cb)
    assert(args[1]=="registry" and flags.main and flags.admissions)
    cb(registry)
  end}
end
dofile("tests/accept.lua")
for index,line in ipairs(vim.api.nvim_buf_get_lines(0,0,-1,false)) do
  if line:find("● user",1,true) then
    vim.api.nvim_win_set_cursor(0,{index,0})
    vim.ui.select=function(items,opts)
      seen[opts.prompt]=true
    end
    vim.fn.maparg("<CR>","n",false,true).callback()
  end
end
assert(seen["main / user"] and seen[registry.resources[2].environment_id.." / user"])
assert(vim.fn.exists(":DBUI")==2 and vim.fn.exists(":DB")==2)
assert(#vim.api.nvim_list_wins()==2)
print("Single-session MAIN / TEST selection PASS")
