-- Only called with a private disposable socket and a generated catalog query.
vim.opt.rtp:prepend(vim.fn.getcwd())
local socket,bin,sql,packages=unpack(arg)
assert(socket and socket:match("^/.+/dit%-bench%-%w+$") and bin:sub(1,1)=="/")
for _,p in ipairs({"vim-dadbod","vim-dadbod-ui"}) do vim.opt.rtp:append(packages.."/"..p) end
vim.cmd("runtime plugin/dadbod.vim")
vim.cmd("runtime plugin/db_ui.vim")
vim.cmd("filetype plugin on")
local pg=require("lw_infra.pg")
local target={environment_id="wt-"..string.rep("a",32),resource="catalog",generation="fixture",
  connection_id="fixture",engine="postgres"}
local function query(q)
  local result=vim.system({bin,"-X","-w","-A","-t","-v","ON_ERROR_STOP=1","-h",socket,
    "-U","catalog_reader","-d","catalog","-c",q},{text=true,timeout=5000}):wait()
  assert(result.code==0,result.stderr)
  return result.stdout
end
local function start() return vim.uv.hrtime() end
local function ms(t) return (start()-t)/1e6 end
local function drawer()
  local t=start()
  local data=vim.json.decode(query(sql))
  assert(#data==2 and data[1][2]=="books")
  pg.show(target,vim.tbl_extend("force",target,{status="PASS",read_only=true,local_only=true,
    model_share_authorized=false,sections={columns={complete=true,rows=data}}}))
  local open=ms(t)
  local picked
  vim.ui.select=function(items,opts,cb)
    for _,item in ipairs(items) do
      if item.label=="public.books" then picked=ms(t); cb(item); return end
    end
  end
  t=start()
  vim.api.nvim_feedkeys("f","mx",false)
  local total=ms(t)
  assert(picked and table.concat(vim.api.nvim_buf_get_lines(0,0,-1,false)):find("title"))
  vim.cmd("close")
  return {open,picked,total-picked}
end
local function psql()
  local t=start()
  local output=""
  local proc=vim.system({bin,"-X","-w","-A","-t","-v","ON_ERROR_STOP=1","-h",socket,
    "-U","catalog_reader","-d","catalog"},{stdin=true,text=true,timeout=10000,
    stdout=function(_,data) if data then output=output..data end end})
  local function command(q,check)
    output=""
    proc:write(q.."\n\\echo DONE\n")
    assert(vim.wait(3000,function() return output:find("DONE",1,true)~=nil end,1) and output:find(check),output)
    return ms(t)
  end
  local open=command("SELECT 1;","1")
  t=start()
  local find=command([[\dt public.books]],"books")
  t=start()
  local columns=command([[\d public.books]],"title")
  proc:write(nil)
  assert(proc:wait().code==0)
  return {open,find,columns}
end
for _,case in ipairs({{"psql",psql},{"Dadbod",drawer}}) do
  local values={{},{},{}}
  case[2]()
  for _=1,7 do
    for i,v in ipairs(case[2]()) do table.insert(values[i],v) end
  end
  for _,a in ipairs(values) do table.sort(a) end
  print(("%s ms median n=7 open=%.3f find=%.3f columns=%.3f"):format(case[1],values[1][4],values[2][4],values[3][4]))
end
