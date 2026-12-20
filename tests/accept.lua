-- Interactive owner run, independent of the user's init.lua and plugin manager.
local root=vim.fn.getcwd()
vim.opt.rtp:prepend(root)
vim.cmd("packadd vim-dadbod")
vim.cmd("packadd vim-dadbod-ui")
vim.cmd("filetype plugin on")
local opts=dofile(root.."/examples/book-catalog/profile.lua")
table.insert(opts.project_roots,vim.fs.dirname(root).."/learning-platform-infrastructure")
opts.lw_path=vim.fn.expand("~/.local/dit/bin/lw")
opts.mappings=true
opts.width=60
require("lw_infra").setup(opts)
local function ready(...)
  for _,value in ipairs({...}) do
    if type(value)~="string" or value=="" then return false end
  end
  return true
end
local test=opts.admissions and "допуск указан, требуется проверка" or "нет DIT_TEST_ADMISSIONS"
local catalog=ready(opts.access_file or "",opts.approval_sha256 or "") and "профиль указан" or "нет профиля"
local jdbc=ready(opts.routes_file or "",opts.routes_sha256 or "") and "маршруты указаны" or "нет маршрутов"
local lines={
  "DIT   /   Проверка за один запуск", "",
  "MAIN  →  PostgreSQL  →  user", "",
  "  i    сверь проект и окружение, затем q",
  "  b    Dadbod  →  f  →  public.user  →  колонки, затем q",
  "  t    psql  →  \\d public.\"user\"  →  \\q",
  "  d    DBeaver  →  lw_user  →  public  →  Tables  →  user",
  "       Data требует прав на все колонки.",
  "       Проверка роли в SQL Editor",
  "       SELECT current_database(), current_user,",
  "              current_setting('transaction_read_only');", "",
  "TEST  ·  "..test,
  "         b  "..catalog.."      d  "..jdbc,
  "         Повтори b и d на допущенном PostgreSQL.",
  "         Для ClickHouse d требует утверждённый маршрут TEST.",
  "Book Catalog  →  local  →  catalog  →  i  (независимый пример).", "",
  "Заверши DBeaver через Cmd+Q. Выйди из Neovim через :qa.",
  "Результат восстановления Keychain появится в терминале.",
}
vim.api.nvim_buf_set_lines(0,0,-1,false,lines)
vim.bo.buftype="nofile"
vim.bo.bufhidden="hide"
vim.bo.modifiable=false
vim.bo.modified=false
vim.wo.number=false
vim.wo.wrap=true
vim.cmd("InfraOpen")
