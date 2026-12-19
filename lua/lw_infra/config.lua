-- Version 1 intentionally accepts only block mappings and literal identifiers.
-- No YAML constructors, anchors, environment expansion, commands or secrets.
local M = {}
local uv = vim.uv or vim.loop
local clients = { postgres = "psql", clickhouse = "clickhouse-client", tarantool = "tt",
  mailpit = "browser", minio = "browser", nats = "nats", redis = "redis-cli",
  mysql = "mysql", grafana = "browser", rabbitmq = "browser", manticore = "mysql" }

function M.parse(text, file)
  local function fail(line, reason) error(("%s:%d: %s"):format(file, line, reason), 0) end
  if #text > 65536 then fail(1, "file exceeds 64 KiB") end
  local root, lines = {}, {}
  local stack, n = { root }, 0
  for line in (text .. "\n"):gmatch("([^\n]*)\n") do
    n = n + 1
    line = line:gsub("\r$", ""):gsub("%s+#.*$", ""):gsub(" +$", "")
    if line ~= "" and not line:match("^#") then
      local pad, key, val = line:match("^( *)([a-z][a-z0-9_-]*): *(.*)$")
      if not pad or #pad % 2 ~= 0 or #pad > 10 or #key > 64 then fail(n, "expected two-space mapping") end
      local level = 1 + #pad / 2
      if not stack[level] then fail(n, "unexpected indentation") end
      local parent = stack[level]
      if parent[key] ~= nil then fail(n, "duplicate key " .. key) end
      lines[parent] = lines[parent] or {}
      lines[parent][key] = n
      for i = #stack, level + 1, -1 do stack[i] = nil end
      if val == "" then
        parent[key] = {}
        stack[level + 1] = parent[key]
      else
        if not line:find(": ") then fail(n, "missing space after colon") end
        if key == "version" and val ~= "1" then fail(n, "expected version 1") end
        val = val:match('^"([^"]+)"$') or val:match("^'([^']+)'$") or val
        if #val > 128 or not val:match("^[%w][%w_.-]*$") then fail(n, "expected literal identifier") end
        parent[key] = val
      end
    end
  end
  local function validate(obj, at, fields)
    if type(obj) ~= "table" or not next(obj) then fail(at, "expected non-empty mapping") end
    if not fields then return end
    for k, v in pairs(obj) do
      if not fields[k] then fail(lines[obj][k], "unknown field " .. k) end
      if type(v) ~= fields[k] then fail(lines[obj][k], "expected " .. fields[k]) end
    end
  end
  validate(root, 1, { version="string", name="string", environments="table" })
  if root.version ~= "1" then fail(lines[root].version or 1, "expected version 1") end
  if not root.name then fail(1, "missing name") end
  validate(root.environments, lines[root].environments or 1)
  local selectors = {}
  for name, e in pairs(root.environments) do
    local at = lines[root.environments][name]
    validate(e, at)
    local p = e.provider
    if p == "dit" then
      validate(e, at, { provider="string", registry="string" })
      if (e.registry ~= "main" and e.registry ~= "worktrees") or selectors[e.registry] then
        fail(lines[e].registry or at, "expected unique main or worktrees registry")
      end
      selectors[e.registry] = true
    else
      if not vim.tbl_contains({"docker-compose","docker","direct","ssh","kubernetes"}, p) then
        fail(lines[e].provider or at, "unknown provider")
      end
      local fields = { provider="string", services="table" }
      if p == "docker-compose" then fields.project = "string" end
      validate(e, at, fields)
      if p == "docker-compose" and (not e.project or e.project == "learning-workspace-local") then
        fail(lines[e].project or at, "expected non-DIT Compose project")
      end
      validate(e.services, lines[e].services or at)
      for key, s in pairs(e.services) do
        local pos = lines[e.services][key]
        local shape = { type="string", client="string", database="string" }
        if p == "docker-compose" or p == "docker" then shape.container = "string" end
        validate(s, pos, shape)
        if shape.container and not s.container then fail(pos, "missing container") end
        if not clients[s.type] then fail(lines[s].type or pos, "unknown service type") end
        if s.client and s.client ~= clients[s.type] and not (s.type == "minio" and s.client == "mc") then
          fail(lines[s].client, "incompatible client")
        end
        s.client = s.client or clients[s.type]
      end
    end
  end
  root.file = file
  return root
end

function M.load(roots)
  local projects, errors, seen, names = {}, {}, {}, {}
  for _, path in ipairs(roots) do
    local ok, err = pcall(function()
      if type(path) ~= "string" or path:sub(1,1) ~= "/" then error("project_roots:1: absolute paths required", 0) end
      local root = uv.fs_realpath(path)
      if not root then error(path .. ":1: missing trusted directory", 0) end
      if seen[root] then return end
      seen[root] = true
      local file = root .. "/.infra.yaml"
      local stat = uv.fs_lstat(file)
      if not stat or stat.type ~= "file" or stat.size > 65536 then
        error(file .. ":1: expected regular file up to 64 KiB", 0)
      end
      local f = assert(io.open(file, "rb"))
      local data = f:read(65537)
      f:close()
      local project = M.parse(data or "", file)
      if names[project.name] then error(file .. ":1: duplicate project " .. project.name, 0) end
      names[project.name] = true
      projects[#projects+1] = project
    end)
    if not ok then errors[#errors+1] = tostring(err) end
  end
  return projects, errors
end
return M
