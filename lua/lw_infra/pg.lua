local M = {}

local function label(s)
  assert(type(s)=="string")
  return (s:gsub("%c","?"))
end

-- DBUI creates its own split. Move only a newly opened drawer, leaving
-- an existing personal DBUI window and its mappings alone.
local api=vim.api
local returns={}
function M.back(explorer)
  if returns[explorer] then return returns[explorer]() end
end

local function drawer(root,explorer)
  if not explorer then return vim.fn["dit_tree#show"]({root}) end
  local win=vim.fn.bufwinid(explorer)
  if win==-1 then return end
  local windows=api.nvim_tabpage_list_wins(0)
  local sizes=vim.fn.winrestcmd()
  local view=api.nvim_win_call(win,vim.fn.winsaveview)
  local existing=false
  for _,w in ipairs(windows) do
    if vim.bo[api.nvim_win_get_buf(w)].filetype=="dbui" then existing=true end
  end
  if not existing then root.label=root.label.." · q back" end
  local buf=vim.fn["dit_tree#show"]({root})
  local split=api.nvim_get_current_win()
  if vim.tbl_contains(windows,split) or api.nvim_win_get_buf(win)~=explorer then return buf end
  local fixed=vim.wo[win].winfixwidth
  vim.bo[explorer].bufhidden="hide"
  api.nvim_win_set_buf(win,buf)
  vim.bo[explorer].bufhidden="wipe"
  api.nvim_set_current_win(win)
  api.nvim_win_close(split,false)
  vim.cmd(sizes)
  vim.wo[win].winfixwidth=true
  api.nvim_win_set_cursor(win,{1,0})
  local function back()
    if not api.nvim_win_is_valid(win) or api.nvim_win_get_buf(win)~=buf
        or not api.nvim_buf_is_valid(explorer) then return end
    api.nvim_set_current_win(win)
    vim.wo[win].winfixwidth=fixed
    api.nvim_win_set_buf(win,explorer)
    vim.fn.winrestview(view)
    return true
  end
  returns[explorer]=back
  vim.keymap.set("n","q",back,{buffer=buf,desc="Back to Infrastructure"})
  vim.keymap.set("n","<Esc>",back,{buffer=buf,desc="Back to Infrastructure"})
  api.nvim_create_autocmd("BufWipeout",{buffer=buf,once=true,callback=function()
    returns[explorer]=nil
    vim.schedule(function()
      if api.nvim_buf_is_valid(explorer) and #vim.fn.win_findbuf(explorer)==0 then
        api.nvim_buf_delete(explorer,{force=true})
      end
    end)
  end})
  return buf
end

function M.show(r,v,explorer)
  assert(v.status=="PASS" and v.read_only==true and v.local_only==true
    and v.model_share_authorized==false and v.engine=="postgres"
    and v.environment_id==r.environment_id and v.generation==r.generation
    and v.connection_id==r.connection_id)
  local section=v.sections.columns
  assert(#section.rows<=500)
  local root={label=label(r.environment_id).." / "..label(r.resource).." · RO",
    expanded=true,children={}}
  if section.complete~=true then root.label=root.label.." · partial" end
  local schema,relation,ns,name
  local choices={}
  for _,row in ipairs(section.rows) do
    if ns~=row[1] then
      ns,name=row[1],nil
      schema={label=label(ns),expanded=true,children={}}
      table.insert(root.children,schema)
    end
    if name~=row[2] then
      name=row[2]
      relation={label=label(name),expanded=false,children={}}
      table.insert(schema.children,relation)
      choices[#choices+1]={schema=#root.children,relation=#schema.children,
        label=schema.label.."."..relation.label}
    end
    choices[#choices].count=#relation.children+1
    table.insert(relation.children,{label=label(row[4]).."  "..label(row[5])
      ..(row[6]=="NO" and " NOT NULL" or "")})
  end
  if #root.children==0 then root.children={{label="No visible columns"}} end
  root.label=root.label.." · f find ("..#choices..")"
  local buf=drawer(root,explorer)
  if not buf then return end
  local version=vim.api.nvim_buf_get_changedtick(buf)
  vim.keymap.set("n","f",function()
    if #choices==0 then return vim.notify("No visible columns") end
    local win=vim.api.nvim_get_current_win()
    vim.ui.select(choices,{
      prompt="Find table · "..root.label,
      format_item=function(item) return item.label.."  ("..item.count..")" end,
    },function(choice)
      if not choice or not vim.api.nvim_win_is_valid(win) or vim.api.nvim_win_get_buf(win)~=buf
          or vim.b[buf].dit_tree_version~=version then return end
      vim.api.nvim_set_current_win(win)
      vim.fn["dit_tree#reveal"](choice.schema,choice.relation)
    end)
  end,{buffer=buf,desc="Find DIT table and expand columns"})
  vim.b[buf].dit_tree_version=version
end

function M.broker_hint(code)
  if code=="DBEAVER_SYNC_BUSY" then
    return "Broker busy. Check make dit-dbeaver-status, then press d again."
  elseif code=="DBEAVER_KEYCHAIN_REPAIR_REQUIRED" then
    return "Quit DBeaver (Cmd+Q). Run make dit-dbeaver-stop then make dit-dbeaver-repair."
  elseif code=="DBEAVER_MANAGED_FILE_DRIFT" then
    return "Review changes in Codechuman-DIT. Run make dit-dbeaver-status."
  elseif code=="DIT_INSTALL_SOURCE_DRIFT" or code=="DIT_USE_UPDATE" then
    return "Run make dit-update dit-check yes=all."
  elseif code=="INSPECT_STALE_SELECTION_REFRESH_REQUIRED" then
    return "Run :InfraRefresh and select the database again."
  elseif code=="MAIN_GUI_NO_VALID_LEASE" or code=="DIT_JDBC_REVIEW_REQUIRED"
      or code=="DBEAVER_SYNC_REQUIRED" or code=="DIT_RUN_PSQL_ALL_FIRST" then
    return "Quit DBeaver (Cmd+Q). Review the plan with make dit-dbeaver services=all yes=all."
  end
  return "Check make dit-dbeaver-status."
end

function M.open(state,r,gui,done,on_step)
  local opts=state.opts
  if not gui then
    for _,plugin in ipairs({{"DB","vim-dadbod"},{"DBUI","vim-dadbod-ui"}}) do
      if vim.fn.exists(":"..plugin[1])~=2 then
        -- lazy.nvim can remove the user site from packpath.
        local site=vim.fn.stdpath("data").."/site"
        local saved=vim.o.packpath
        vim.opt.packpath:prepend(site)
        pcall(vim.cmd,"packadd "..plugin[2])
        vim.o.packpath=saved
      end
      if vim.fn.exists(":"..plugin[1])~=2 then return done("Run make dit-gui-setup and restart Neovim") end
    end
  end
  local args=gui and {"dbeaver","open","--confirm-open","--state-dir",
    opts.dbeaver_state_dir or vim.fn.expand("~/.local/dit/dbeaver")} or {"inspect","pg-tree"}
  local main=r.kind=="main"
  if gui then
    if r.project then vim.list_extend(args,{"--expect-project",r.project}) end
    if r.database then vim.list_extend(args,{"--expect-database",r.database}) end
  end
  if gui and r.engine=="clickhouse" then
    if r.kind~="worktree" or not opts.admissions or not opts.routes_file or not opts.routes_sha256 then
      return done("DBEAVER_TEST_CLICKHOUSE_ROUTE_REQUIRED")
    end
    vim.list_extend(args,{"--engine","clickhouse"})
  end
  local resume=gui and main and not opts.main_authority_file and not opts.main_access_file
    and (not opts.dbeaver_state_dir or opts.dbeaver_state_dir==vim.fn.expand("~/.local/dit/dbeaver"))
  if resume then table.insert(args,"--auto-broker") end
  if gui and not main and opts.routes_file and opts.routes_sha256 then
    vim.list_extend(args,{"--routes-file",opts.routes_file,"--routes-sha256",opts.routes_sha256})
  end
  vim.list_extend(args,{"--env",r.environment_id,"--connection",r.connection_id,"--generation",r.generation})
  local started=vim.uv.hrtime()
  return state.client:run(args,{progress=resume and on_step or nil,timeout_ms=resume and 600000 or nil,main=main,main_read=main,admissions=not main,read=not main and not gui},
    function(v,err)
      if not v or v.status~="PASS" then return done(err or (v and v.code) or "ACCESS_BLOCKED") end
      if gui then
        if v.connection_id~=r.connection_id or v.launch_requested~=true
            or v.environment_id~=r.environment_id or v.generation~=r.generation
            or v.engine~=r.engine or v.project~=r.project or (r.database and v.database~=r.database)
            then return done("INVALID_RECEIPT") end
        return done(nil,"DBeaver launch requested")
      end
      return done(nil,("Dadbod UI · %.2fs"):format((vim.uv.hrtime()-started)/1e9),v)
    end)
end
return M
