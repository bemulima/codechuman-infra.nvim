-- Load only from this trusted example. No host port, external credentials or DIT.
local root=vim.fs.dirname(vim.uv.fs_realpath(debug.getinfo(1,"S").source:sub(2)))
return {
  project_roots={root},
  connections={
    ["book-catalog/local/catalog"]={
      provider="docker-compose", type="postgres", file=root.."/.infra.yaml",
      open=function(id,_,context)
        assert(#id==64 and id:match("^%x+$"))
        vim.cmd("botright new")
        local args={"docker"}
        if context then vim.list_extend(args,{"--context",context}) end
        vim.list_extend(args,{"exec","-it","--user","nobody",id,
          "psql","-X","-w","-U","catalog_reader","-d","catalog"})
        local job=vim.fn.jobstart(args, {term=true,cwd="/"})
        assert(job>0)
        vim.cmd("startinsert")
      end,
    },
  },
}
