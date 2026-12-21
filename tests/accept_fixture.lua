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
    if args[2]=="pg-tree" then
      return cb(vim.tbl_extend("force",registry.resources[1],{status="PASS",read_only=true,
        local_only=true,model_share_authorized=false,sections={columns={complete=true,
        rows={{"public","user",1,"id","uuid","NO"}}}}}))
    end
    assert(args[1]=="registry" and flags.main and flags.admissions)
    cb(registry)
  end}
end
local setup=require("lw_infra").setup
local options
require("lw_infra").setup=function(opts) options=opts; return setup(opts) end
vim.env.DIT_ACCEPT_BOOK_ID=string.rep("e",64)
vim.env.DIT_ACCEPT_COLD="1"
dofile("tests/accept.lua")
require("lw_infra").setup=setup
local profile=options.connections["book-catalog/local/catalog"]
assert(profile.context=="desktop-linux")
assert(not pcall(profile.open,string.rep("d",64)))
local old=vim.fn.jobstart
local command
vim.fn.jobstart=function(argv) command=argv; return 1 end
profile.open(vim.env.DIT_ACCEPT_BOOK_ID)
assert(command[2]=="--context" and command[3]=="desktop-linux" and command[4]=="exec")
assert(vim.tbl_contains(command,vim.env.DIT_ACCEPT_BOOK_ID) and vim.tbl_contains(command,"catalog_reader"))
vim.fn.jobstart=old
vim.cmd("stopinsert")
vim.cmd("close")
local checklist=table.concat(vim.api.nvim_buf_get_lines(1,0,-1,false)," ")
assert(checklist:find("Брокер остановлен") and checklist:find("Check status"))
assert(vim.fn.maparg(" it","n"):find("InfraPsqlToggle"))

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
local api=vim.api
local explorer,win=api.nvim_get_current_buf(),api.nvim_get_current_win()
local width=api.nvim_win_get_width(win)
local right=vim.fn.bufwinid(1)
local function key(k) api.nvim_feedkeys(vim.keycode(k),"mx",false) end
for i,line in ipairs(api.nvim_buf_get_lines(0,0,-1,false)) do
  if line:find("● user",1,true) then api.nvim_win_set_cursor(win,{i,0}); break end
end
local pos=api.nvim_win_get_cursor(win)
vim.ui.select=function(items,opts,choose)
  assert(items[5][2]=="dadbod")
  choose(items[5],5)
end
for _,keys in ipairs({{"<CR>","q"},{"b","<Esc>"},{"b","<Cmd>InfraOpen<CR>"}}) do
  key(keys[1])
  assert(vim.bo.filetype=="dbui" and api.nvim_get_current_win()==win)
  assert(#api.nvim_list_wins()==2 and api.nvim_win_get_buf(right)==1)
  assert(api.nvim_win_get_width(win)==width)
  api.nvim_win_set_cursor(win,{3,0})
  key("<CR>")
  assert(table.concat(api.nvim_buf_get_lines(0,0,-1,false)):find("uuid"))
  key(keys[2])
  assert(api.nvim_get_current_buf()==explorer and vim.deep_equal(api.nvim_win_get_cursor(win),pos))
  assert(#api.nvim_list_wins()==2 and api.nvim_win_get_width(win)==width)
end
print("Single-session MAIN / TEST selection and Dadbod return PASS")

-- The picker may restore focus to a different row before invoking its callback.
-- A click must stay on the selected TEST. The command still follows the cursor.
local wt=registry.resources[2]
local function change(ch)
  return vim.tbl_extend("force",wt,{engine="clickhouse",resource="statistics",
    connection_id="dit-"..string.rep(ch,32),environment_id="wt-"..string.rep(ch,32)})
end
local first,second=change("c"),change("d")
registry.resources={first,second}
local ui=require("lw_infra")
ui.setup({lw_path="/fixture/lw",dadbod=true,admissions="/fixture/admit",
  access_file="/fixture/test",approval_sha256=string.rep("a",64)})
ui.refresh()
local found={}
for i,line in ipairs(vim.api.nvim_buf_get_lines(0,0,-1,false)) do
  if line:find("● statistics",1,true) then table.insert(found,i) end
end
assert(#found==2)
vim.api.nvim_win_set_cursor(0,{found[1],0})
vim.ui.select=function(items,_,choose)
  for _,action in ipairs(items) do
    if action[2]=="dadbod" then
      vim.api.nvim_win_set_cursor(0,{found[2],0})
      return choose(action)
    end
  end
  error("missing Dadbod action")
end
vim.fn.maparg("<CR>","n",false,true).callback()
assert(vim.b.db:find(first.connection_id,1,true))
vim.cmd("close")
vim.cmd("InfraDadbod")
assert(vim.b.db:find(second.connection_id,1,true))
print("TEST picker binding PASS")
