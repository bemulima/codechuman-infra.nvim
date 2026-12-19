-- Only buffers started by this plugin participate in session management.
local api = vim.api
local M = {}
local sessions, serial = {}, 0
local opts = {}

local function root()
  return vim.fn.resolve(vim.t.project_root or vim.fn.getcwd())
end

local function height()
  return math.max(1, math.floor((vim.o.lines - vim.o.cmdheight) * (opts.height or 0.4) + 0.5))
end

local function screen()
  return { relative="editor", row=0, col=0, width=vim.o.columns,
    height=math.max(1,vim.o.lines-vim.o.cmdheight-1) }
end

local function owns(w, s)
  return w and api.nvim_win_is_valid(w) and api.nvim_win_get_buf(w)==s.buf
end

local function latest(kind)
  local best
  for _, s in pairs(sessions) do
    if s.kind==kind and s.tab==api.nvim_get_current_tabpage() and s.root==root()
        and (not best or s.order>best.order) then best=s end
  end
  return best
end

local function restore(s)
  if owns(s.full,s) then api.nvim_win_close(s.full,true) end
  s.full=nil
end

local function hide(s)
  restore(s)
  if owns(s.win,s) then
    s.height=api.nvim_win_get_height(s.win)
    if not pcall(api.nvim_win_hide,s.win) then
      api.nvim_win_set_buf(s.win,api.nvim_create_buf(true,false))
    end
  end
  s.win=nil
end

local function dispose(s)
  sessions[s.buf]=nil
  hide(s)
  if api.nvim_buf_is_valid(s.buf) then api.nvim_buf_delete(s.buf,{force=true}) end
end

local function show(s, full)
  local was_full=owns(s.full,s)
  restore(s)
  if not owns(s.win,s) then
    vim.cmd("botright "..(s.height or height()).."split")
    s.win=api.nvim_get_current_win()
    api.nvim_win_set_buf(s.win,s.buf)
    vim.wo.statusline=s.label
  end
  api.nvim_set_current_win(s.win)
  if full and not was_full then
    s.full=api.nvim_open_win(s.buf,true,vim.tbl_extend("force",screen(),{style="minimal",border="none"}))
  end
  if not s.keep_output then vim.cmd("startinsert") end
end

local function bind(s)
  local function map(modes,key,action)
    if key and key~="" then vim.keymap.set(modes,key,action,{buffer=s.buf,silent=true}) end
  end
  local keys=opts.keys or {}
  map("t",keys.normal or "<Esc><Esc>",[[<C-\><C-n>]])
  for _,dir in ipairs({"h","j","k","l"}) do
    map("t",keys[dir] or "<C-"..dir..">",function()
      vim.cmd("stopinsert")
      restore(s)
      if owns(s.win,s) then api.nvim_set_current_win(s.win) end
      vim.cmd("wincmd "..dir)
    end)
  end
  local function resize(delta)
    return function()
      if owns(s.full,s) then restore(s) end
      if owns(s.win,s) then
        local size=api.nvim_win_get_height(s.win)+delta
        api.nvim_win_set_height(s.win,math.max(1,math.min(size,vim.o.lines-3)))
        s.height=api.nvim_win_get_height(s.win)
      end
    end
  end
  map({"n","t"},keys.grow or "<M-Up>",resize(opts.step or 3))
  map({"n","t"},keys.shrink or "<M-Down>",resize(-(opts.step or 3)))
  map("n","q",function() if s.keep_output then dispose(s) else hide(s) end end)
end

function M.start(kind, argv, job, context, full)
  local buf=api.nvim_create_buf(false,true)
  local name=context.resource
  local s={buf=buf,kind=kind,tab=api.nvim_get_current_tabpage(),root=root(),order=0,
    label=kind=="psql" and (" MAIN / "..name.." | psql | READ ONLY | local ") or
      kind=="metadata" and (" "..context.environment_id.." / "..name.." | DIT READ ONLY ") or
      kind=="mc" and (" "..name.." | mc ls ") or " Codex | read-only "}
  vim.bo[buf].bufhidden="hide"
  vim.bo[buf].swapfile=false
  vim.bo[buf].modeline=false
  vim.b[buf].dit_local_only=true
  vim.b[buf].lw_infra_context=context
  if kind=="codex" then vim.b[buf].dit_codex_root=s.root end
  sessions[buf]=s
  api.nvim_create_autocmd("BufEnter",{buffer=buf,callback=function()
    serial=serial+1
    s.order=serial
  end})
  api.nvim_create_autocmd("BufWipeout",{buffer=buf,once=true,callback=function() sessions[buf]=nil end})
  api.nvim_create_autocmd("TermClose",{buffer=buf,once=true,callback=function()
    s.keep_output=vim.v.event.status~=0 or kind=="mc"
    vim.schedule(function()
      if sessions[buf]~=s then return end
      if not s.keep_output then dispose(s)
      elseif not owns(s.win,s) then
        vim.notify(kind.." session ended: "..(name or s.root),vim.log.levels.WARN)
        dispose(s)
      end
    end)
  end})
  show(s,false)
  local ok,id=pcall(vim.fn.jobstart,argv,vim.tbl_extend("force",job,{term=true}))
  if not ok or id<=0 then
    dispose(s)
    vim.notify("Could not start "..kind,vim.log.levels.ERROR)
    return
  end
  bind(s)
  if full then show(s,true) end
  return buf
end

function M.toggle(kind,full)
  local s=latest(kind)
  if s and not s.keep_output then
    if not full and (owns(s.win,s) or owns(s.full,s)) then hide(s) else show(s,full) end
    return
  end
  if s then dispose(s) end
  if kind=="psql" then return false end
  local exe=vim.fn.exepath("codex")
  if exe=="" then vim.notify("Codex CLI not found",vim.log.levels.ERROR); return end
  M.start("codex",{exe,"--sandbox","read-only"},{cwd=root()},
    {operation="codex",local_only=true},full)
end

function M.close()
  local s=latest("psql")
  if s then dispose(s) else vim.notify("No active psql session in this project") end
end

function M.setup(config)
  opts=config or {}
  assert(type(opts.height or 0.4)=="number" and (opts.height or 0.4)>0
    and (opts.height or 0.4)<=1, "terminal.height must be a fraction in (0,1]")
  assert(type(opts.step or 3)=="number" and (opts.step or 3)>=1
    and (opts.step or 3)%1==0, "terminal.step must be a positive integer")
  local group=api.nvim_create_augroup("InfraTerminals",{clear=true})
  api.nvim_create_autocmd("VimResized",{group=group,callback=function()
    for _,s in pairs(sessions) do
      if owns(s.full,s) then api.nvim_win_set_config(s.full,screen()) end
    end
  end})
  api.nvim_create_autocmd({"DirChanged","TabClosed"},{group=group,callback=function()
    vim.schedule(function()
      for _,s in pairs(sessions) do
        if not api.nvim_tabpage_is_valid(s.tab) then dispose(s)
        elseif s.tab==api.nvim_get_current_tabpage() and root()~=s.root then hide(s) end
      end
    end)
  end})
end
return M
