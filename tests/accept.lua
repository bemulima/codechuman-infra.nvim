-- Interactive owner run, independent of the user's init.lua and plugin manager.
local root=vim.fn.getcwd()
vim.opt.rtp:prepend(root)
vim.cmd("packadd vim-dadbod")
vim.cmd("packadd vim-dadbod-ui")
vim.cmd("filetype plugin on")
vim.g.mapleader=" "
local opts=dofile(root.."/examples/book-catalog/profile.lua")
local id=vim.env.DIT_ACCEPT_BOOK_ID or ""
local profile=opts.connections["book-catalog/local/catalog"]
if #id==64 and id:match("^%x+$") then
  profile.context="desktop-linux"
  local open=profile.open
  profile.open=function(actual,key)
    assert(actual==id,"BOOK_CONTAINER_CHANGED")
    return open(actual,key,profile.context)
  end
else
  opts.connections={}
end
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
  "1–3   :InfraValidate → q. Сверь проекты, сверни h, раскрой l.",
  "      Нажми r на user. Выбор должен сохраниться.", "",
  "4     MAIN → PostgreSQL → user",
  "  i    сверь проект и окружение, затем q",
  "  t    psql → Esc Esc, Space i t скрыть/вернуть, Space i f развернуть.",
  "       Вернись к вводу клавишей i, если нужно. \\d public.\"user\"  →  \\q",
  "       Повтори для course. Используй \\dt вместо \\d public.\"user\".", "",
  "5   o  Mailpit и MinIO. Проверь localhost и назначение UI.",
  "6   n  statistics, storage, nats, identity, sandbox. Выход q.",
  "       В storage повтори buckets, проверь ↑ ↓ ← → в консоли t.", "",
  "7   b  user → Dadbod → f → public.user → колонки. q или Esc → Infrastructure.",
  vim.env.DIT_ACCEPT_COLD=="1" and "       Брокер остановлен. Нажми d → Open DBeaver. Дождись запуска."
    or "       Проверка через уже запущенный брокер.",
  "       Если открыл вручную и видишь Connection lost, закрой DBeaver (Cmd+Q) и нажми d.",
  "  d    DBeaver  →  lw_user  →  public  →  Tables  →  user",
  "       Data требует прав на все колонки.",
  "       Проверка роли в SQL Editor",
  "       SELECT current_database(), current_user,",
  "              current_setting('transaction_read_only');", "",
  "       Проверь базу lw_user и роль dit_main_ro_user.",
  "       Закрой DBeaver через Cmd+Q. После восстановления повтори d для course.", "",
  "8     TEST  ·  "..test,
  "         b  "..catalog.."      d  "..jdbc,
  "         Повтори b и d на допущенном PostgreSQL.",
  "         Для ClickHouse d требует утверждённый маршрут TEST.",
  "       Проверь o и n в TEST. Не подменяй TEST окружением MAIN.",
  profile.context and "Book Catalog → local → catalog → Enter → Check status → t"
    or "Book Catalog · запуск контейнера пропущен или заблокирован.",
  profile.context and "SELECT count(*) FROM public.books;  Ожидается 2. Выход \\q." or "", "",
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
