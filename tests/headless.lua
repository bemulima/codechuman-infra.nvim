-- nvim --headless -u NONE -l tests/headless.lua
local root = vim.fn.getcwd()
vim.opt.rtp:prepend(root)
local view = require("lw_infra.view")
local e1, e2 = "wt-" .. string.rep("a", 32), "wt-" .. string.rep("b", 32)
local function row(env, id)
  return { environment_id = env, connection_id = "dit-" .. string.rep(id, 32),
    engine = "postgres", kind = "worktree", project = "fixture",
    resource = "student", state = "RUNNING", access_status = "PENDING_EXACT_CONTAINER_BINDING",
    generation = string.rep("c", 64), credential_ref = "not-for-ui" }
end
local resources = assert(view.resources({ schema = "dit-registry.v1", resources = { row(e1, "a"), row(e2, "b") } }))
assert(#resources == 2 and resources[1].credential_ref == nil)
local lines, nodes = view.tree(resources, nil, {})
local groups = 0
for _, node in pairs(nodes) do if node.kind == "resource" then groups = groups + 1 end end
assert(groups == 2)
assert(table.concat(lines, "\n"):find("TEST / fixture", 1, true))
local filtered = view.tree(resources, e2, {})
assert(not table.concat(filtered, "\n"):find("aaaaaa", 1, true))
local invalid = row(e1, "a")
invalid.resource = "bad\nname"
assert(view.resources({ schema = "dit-registry.v1", resources = { invalid } }) == nil)
local context = { environment_id = e1, operation = "fixture", local_only = true }
local result = view.result_lines(context, { status = "PASS", sections = {
  preview = { columns = { "value" }, rows = { { "x\nESC" } }, complete = true }
} })
assert(table.concat(result, "\n"):find("x\\x0aESC", 1, true))
local buf = view.scratch("result", context, result, false)
assert(vim.bo[buf].swapfile == false and vim.bo[buf].undofile == false)
assert(vim.bo[buf].modeline == false and vim.bo[buf].modifiable == false)
assert(vim.api.nvim_buf_get_var(buf, "lw_infra_context").environment_id == e1)
require("lw_infra").setup({ lw_path = "/fixture/lw", mappings = false })
assert(vim.fn.exists(":InfraOpen") == 2 and vim.fn.exists(":InfraRun") == 2)
assert(vim.fn.exists(":InfraCompare") == 2 and vim.fn.exists(":InfraCancel") == 2)
local infra = require("lw_infra")
local url = "dit://" .. e1 .. "/" .. resources[1].connection_id .. "/" .. resources[1].generation
assert(infra.dadbod_url(url) == url)
assert(not pcall(infra.dadbod_url, url .. "?password=bad"))
local main_url = "dit://main/" .. resources[1].connection_id .. "/" .. resources[1].generation
assert(not pcall(infra.dadbod_url, main_url))
assert(vim.fn.exists(":InfraDadbod") == 2 and vim.fn.exists(":InfraReadiness") == 2)
vim.g.mapleader = " "
vim.keymap.set("n", "<leader>c", "<cmd>close<CR>")
infra.setup({ lw_path = "/fixture/lw", mappings = true })
assert(vim.fn.maparg(" c", "n") == "<Cmd>close<CR>")
assert(vim.fn.maparg(" cc", "n") == "")
assert(vim.fn.exists(":InfraCodex") == 2)
infra.setup({ lw_path = "/fixture/lw", mappings = true, codex_prefix = "k" })
assert(vim.fn.maparg(" kk", "n") == "<Cmd>InfraCodex<CR>")
vim.keymap.del("n", "<leader>c")
infra.setup({ lw_path = "/fixture/lw", mappings = true })
assert(vim.fn.maparg(" cc", "n") == "<Cmd>InfraCodex<CR>")
local pg = row("main", "b")
pg.kind, pg.resource, pg.access_status = "main", "user", "PENDING_MAIN_READONLY_BINDING"
local new_client=require("lw_infra.client").new
local fixture_client = { path = "/bin/echo", run = function(_, _, _, cb)
    cb({ schema = "dit-registry.v1", resources = { pg } })
    return function() end
  end }
require("lw_infra.client").new = function() return fixture_client end
infra.setup({ lw_path = "/bin/echo" })
infra.open()
for i, line in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
  if line:find("user ", 1, true) then vim.api.nvim_win_set_cursor(0, { i, 0 }) end
end
vim.ui.select = function(items, _, callback)
  assert(items[1][2] == "psql")
  callback(items[1])
end
local explorer = vim.api.nvim_get_current_win()
local function check_terminal(expected)
  local win = vim.api.nvim_get_current_win()
  assert(win ~= explorer and vim.bo.buftype == "terminal" and vim.bo.bufhidden == "hide" and not vim.bo.swapfile)
  assert(vim.b.lw_infra_context.local_only)
  local argv = vim.api.nvim_get_chan_info(vim.b.terminal_job_id).argv
  assert(table.concat(argv, " ", 2) == expected)
  assert(vim.wait(1500, function() return not vim.api.nvim_win_is_valid(win) end))
  assert(vim.api.nvim_get_current_win() == explorer)
end
vim.fn.maparg("<CR>", "n", false, true).callback()
check_terminal("psql " .. pg.connection_id .. " --generation " .. pg.generation)
vim.cmd("InfraPsql user")
check_terminal("psql user")
fixture_client.path = vim.fn.exepath("false")
local failure
vim.api.nvim_create_autocmd("TermClose", {
  once = true, callback = function() failure = vim.v.event.status end,
})
vim.cmd("InfraPsql user")
local failed = vim.api.nvim_get_current_win()
assert(vim.wait(1500, function() return failure ~= nil end))
assert(failure ~= 0)
vim.wait(30)
assert(vim.api.nvim_get_current_win() == failed and failed ~= explorer)
vim.cmd("close!")
do
  local original,steps=vim.system,{}
  vim.system=function(_,opts)
    opts.stderr(nil,"ignored\nDIT_JD")
    opts.stderr(nil,"BC ROLE 12\nDIT_JDBC TLS 1\n")
    return {}
  end
  new_client({lw_path="/bin/echo"}):run({},
    {progress=function(step) table.insert(steps,step) end},function() end)
  vim.system=original
  assert(vim.wait(500,function() return #steps==2 end))
  assert(vim.deep_equal(steps,{"ROLE 12","TLS 1"}))
end
print("DIT Neovim source fixture PASS")
vim.cmd("qa!")
