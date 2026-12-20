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
    end
    table.insert(relation.children,{label=label(row[4]).."  "..label(row[5])
      ..(row[6]=="NO" and " NOT NULL" or "")})
  end
  if #root.children==0 then root.children={{label="No visible columns"}} end
  vim.fn["dit_tree#show"]({root})
end

function M.open(state,r,gui,done)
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
  local resume=gui and main and not opts.main_authority_file and not opts.main_access_file
    and (not opts.dbeaver_state_dir or opts.dbeaver_state_dir==vim.fn.expand("~/.local/dit/dbeaver"))
  if resume then table.insert(args,"--auto-broker") end
  if gui and not main and opts.routes_file and opts.routes_sha256 then
    vim.list_extend(args,{"--routes-file",opts.routes_file,"--routes-sha256",opts.routes_sha256})
  end
  vim.list_extend(args,{"--env",r.environment_id,"--connection",r.connection_id,"--generation",r.generation})
  local started=vim.uv.hrtime()
  return state.client:run(args,{timeout_ms=resume and 600000 or nil,main=main,main_read=main,admissions=not main,read=not main and not gui},
    function(v,err)
      if not v or v.status~="PASS" then return done(err or (v and v.code) or "ACCESS_BLOCKED") end
      if gui then
        if v.connection_id~=r.connection_id or v.launch_requested~=true then return done("INVALID_RECEIPT") end
        return done(nil,"DBeaver launch requested")
      end
      return done(nil,("Dadbod UI · %.2fs"):format((vim.uv.hrtime()-started)/1e9),v)
    end)
end
return M
