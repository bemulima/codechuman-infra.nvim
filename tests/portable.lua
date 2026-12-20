-- No Python, DIT, Docker, actual user config or external database required.
local root=vim.fn.getcwd()
vim.opt.rtp:prepend(root)
local opts=dofile(root.."/examples/book-catalog/profile.lua")
table.insert(opts.project_roots,root.."/examples/compose")
local config=require("lw_infra.config")
local providers=require("lw_infra.providers")
local projects,errors=config.load(opts.project_roots)
assert(#projects==2 and #errors==0)
local rows,dit=providers.discover(projects,opts)
assert(#rows==3 and not next(dit))
local a,b=rows[1],rows[2]
assert(a.service==b.service and a.spec.database==b.spec.database and a.env==b.env)
assert(a.id~=b.id and a.profile and not b.profile)
local identity=string.rep("a",64)
local other=string.rep("b",64)
local output=identity.."|catalog-db|running|dit-book-catalog|db\n"..other.."|library-db|running|library-dev|db"
local calls=0
vim.system=function(argv,options,done)
  assert(argv[1]=="docker" and argv[2]=="ps" and options.cwd=="/")
  assert(argv[#argv]=="label=com.docker.compose.service=db")
  calls=calls+1
  done({code=0,stdout=output})
end
local function probe(r)
  providers.check(r,function(s,id) r.status,r.identity=s,id end)
  assert(vim.wait(500,function() return r.status=="RUNNING" end))
end
probe(a); probe(b)
assert(a.identity==identity and b.identity==other)
assert(#providers.actions(b)==2)
local opened
a.profile.open=function(id,key) opened={id,key} end
providers.open(a,function(s) assert(s=="RUNNING") end)
assert(vim.wait(500,function() return opened~=nil end))
assert(opened[1]==identity and opened[2]==a.id)
opened=nil
output=output:gsub(identity,other)
local stale
providers.open(a,function(s) stale=s end)
assert(vim.wait(500,function() return stale~=nil end) and stale=="STALE_TARGET" and not opened)
local ui=require("lw_infra")
vim.api.nvim_create_user_command("InfraOpen",function() error("legacy command") end,{})
opts.mappings=true
vim.keymap.set("n","<leader>ii",":echo 'personal'<CR>")
ui.setup(opts)
ui.setup(opts)
assert(vim.fn.maparg("<leader>ii","n"):find("personal"))
vim.cmd("InfraOpen")
local content=table.concat(vim.api.nvim_buf_get_lines(0,0,-1,false)," ")
assert(content:find("Book Catalog") and content:find("Library") and calls==4,content)
print("Independent Compose, selection isolation and migration PASS")
