vim.opt.rtp:prepend(vim.fn.getcwd())
if arg[1] then
local dir=arg[1]
for _,p in ipairs({"vim-dadbod","vim-dadbod-ui"}) do vim.opt.rtp:append(dir.."/"..p) end
vim.cmd("runtime plugin/dadbod.vim")
vim.cmd("runtime plugin/db_ui.vim")
end
vim.cmd("filetype plugin on")
local pg=require("lw_infra.pg")
local r={resource="user",environment_id="main",connection_id="dit-test",generation="one",kind="main"}
local v=vim.tbl_extend("force",r,{engine="postgres",local_only=true,read_only=true,
  model_share_authorized=false,status="PASS",sections={columns={complete=true,
  rows={{"public","user",1,"id","uuid","NO"},{"public","user",2,"email","text","YES"}}}}})
local function contents() return table.concat(vim.api.nvim_buf_get_lines(0,0,-1,false),"\n") end
local state={opts={},client={run=function(_,args,opts,cb)
  assert(args[2]=="pg-tree" and opts.main and opts.main_read and not opts.read)
  cb(v)
end}}
local received
pg.open(state,r,false,function(err,_,value) assert(not err,err) received=value end)
assert(received==v)
for _=1,2 do
  pg.show(r,v)
  assert(vim.bo.filetype=="dbui" and contents():find("public") and not contents():find("uuid"),contents())
  vim.api.nvim_win_set_cursor(0,{3,0})
  vim.api.nvim_feedkeys(vim.keycode("<CR>"),"mx",false)
  assert(contents():find("uuid NOT NULL"),contents())
  vim.cmd("close")
end
local select=vim.ui.select
table.insert(v.sections.columns.rows,{"second","user",1,"nickname","text","YES"})
v.sections.columns.complete=false
pg.show(r,v)
local function key(k) vim.api.nvim_feedkeys(vim.keycode(k),"mx",false) end
key("<CR>")
assert(not contents():find("public"))
local pending
vim.ui.select=function(items,opts,cb)
  assert(#items==2 and opts.format_item(items[2])=="second.user  (1)")
  pending=function() cb(items[2]) end
end
key("f")
pending()
assert(contents():find("nickname") and not contents():find("uuid") and contents():find("partial"))
assert(vim.api.nvim_get_current_line():find("user"))
key("f")
vim.cmd("close")
pending()
vim.ui.select=select
v.generation="other"
assert(not pcall(pg.show,r,v))
print("Dadbod drawer PASS")
for _,kind in ipairs({"main","test"}) do
  local target=vim.tbl_extend("force",r,{kind=kind,environment_id=kind})
  local client={run=function(_,args,opts,cb)
    assert(vim.tbl_contains(args,"--auto-broker")== (kind=="main"))
    assert(vim.tbl_contains(args,"--confirm-open"))
    cb({status="PASS",connection_id=target.connection_id,launch_requested=true})
  end}
  pg.open({client=client,opts={}},target,true,function(err) assert(not err,err) end)
end
