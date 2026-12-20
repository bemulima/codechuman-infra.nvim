local M = {}

local function label(s)
  assert(type(s)=="string")
  return (s:gsub("%c","?"))
end

function M.show(r,v)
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
  local buf=vim.fn["dit_tree#show"]({root})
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
  if code=="DBEAVER_KEYCHAIN_REPAIR_REQUIRED" then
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
