-- Pure tree projection and local-only result rendering.
local M = {}
local engines = {
  postgres = "PostgreSQL", clickhouse = "ClickHouse", manticore = "Manticore",
  tarantool = "Tarantool", nats = "NATS", minio = "MinIO", mailpit = "Mailpit",
  redis = "Redis",
}

local function token(value, pattern)
  return type(value) == "string" and #value <= 128 and value:match(pattern) ~= nil
end
local function hexid(value, prefix, length)
  return type(value) == "string" and #value == #prefix + length
    and value:sub(1, #prefix) == prefix and value:sub(#prefix + 1):match("^[0-9a-f]+$") ~= nil
end
local function env_id(value)
  return value == "main" or hexid(value, "wt-", 32)
end

function M.resources(value)
  if type(value) ~= "table" or value.schema ~= "dit-registry.v1"
    or type(value.resources) ~= "table" or #value.resources > 4096 then
    return nil, "REGISTRY_RESPONSE_INVALID"
  end
  local resources, seen = {}, {}
  for _, row in ipairs(value.resources) do
    if type(row) ~= "table" or not env_id(row.environment_id)
      or not hexid(row.connection_id, "dit-", 32) or seen[row.connection_id]
      or not engines[row.engine] or not token(row.project, "^[a-z0-9_.-]+$")
      or not token(row.resource, "^[a-z0-9_-]+$")
      or not token(row.state, "^[A-Z_]+$") or not token(row.access_status, "^[A-Z_]+$")
      or (row.kind ~= "main" and row.kind ~= "worktree")
      or ((row.environment_id == "main") ~= (row.kind == "main")) then
      return nil, "REGISTRY_RESPONSE_INVALID"
    end
    local generation = row.generation
    if generation == vim.NIL then generation = nil end
    if generation ~= nil and not hexid(generation, "", 64) then
      return nil, "REGISTRY_RESPONSE_INVALID"
    end
    seen[row.connection_id] = true
    -- Discard endpoints, paths, credential references, and raw response objects.
    resources[#resources + 1] = {
      environment_id = row.environment_id, connection_id = row.connection_id,
      engine = row.engine, project = row.project, resource = row.resource,
      database = token(row.database, "^[%w_]+$") and row.database or nil,
      kind = row.kind, state = row.state, access_status = row.access_status,
      generation = generation,
      service = token(row.container_service, "^[a-z0-9_.-]+$") and row.container_service or nil,
    }
  end
  table.sort(resources, function(a, b)
    return table.concat({ a.environment_id, a.engine, a.resource, a.connection_id }, "/")
      < table.concat({ b.environment_id, b.engine, b.resource, b.connection_id }, "/")
  end)
  return resources
end

M.tree = require("lw_infra.tree").render

local function cell(value)
  local text
  if value == vim.NIL or value == nil then text = "NULL"
  elseif type(value) == "table" then
    local ok, encoded = pcall(vim.json.encode, value)
    text = ok and encoded or "[invalid]"
  else text = tostring(value) end
  text = text:gsub("[%c]", function(c) return string.format("\\x%02x", c:byte()) end)
  -- Bound the display by Unicode characters, not raw byte slices.
  if vim.fn.strchars(text) > 160 then text = vim.fn.strcharpart(text, 0, 157) .. "..." end
  return text
end

function M.result_lines(context, value)
  local lines = {
    "ENV: " .. context.environment_id,
    "RESOURCE: " .. (context.resource or context.engine or "services"),
    "READ ONLY | LOCAL DATA | NOT AI CONTEXT",
    "STATUS: " .. cell(value.status or "UNVERIFIED"), "",
  }
  if value.code then lines[#lines + 1] = "CODE: " .. cell(value.code) end
  if type(value.sections) == "table" then
    local names = vim.tbl_keys(value.sections)
    table.sort(names)
    for _, name in ipairs(names) do
      local section = value.sections[name]
      if type(section) == "table" and type(section.columns) == "table"
        and type(section.rows) == "table" then
        lines[#lines + 1] = "== " .. cell(name) .. " =="
        if name == "tables" and #section.rows == 0 and value.status == "PASS" then
          lines[#lines + 1] = "No tables visible to this role. The database may contain other tables."
          if context.environment_id == "main" and context.engine == "postgres" then
            lines[#lines + 1] = "PostgreSQL: try :InfraPsql " .. cell(context.resource) .. " then \\dt public.*"
          end
        end
        local header = {}
        for _, c in ipairs(section.columns) do header[#header + 1] = cell(c) end
        lines[#lines + 1] = table.concat(header, " | ")
        for _, row in ipairs(section.rows) do
          local values = {}
          for i = 1, #header do values[#values + 1] = cell(row[i]) end
          lines[#lines + 1] = table.concat(values, " | ")
        end
        lines[#lines + 1] = section.complete == true and "(complete)" or "(bounded/incomplete)"
        lines[#lines + 1] = ""
      end
    end
  elseif type(value.services) == "table" then
    for _, r in ipairs(value.services) do
      lines[#lines + 1] = cell(r.service) .. " | " .. cell(r.state)
    end
  elseif value.schema == "dit-column-diff.v1" then
    for _, field in ipairs({ "added", "removed", "changed" }) do
      lines[#lines + 1] = field .. ": " .. cell(value[field])
    end
  end
  return lines
end

function M.scratch(kind, context, lines, modifiable)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  vim.bo[buf].undofile = false
  vim.bo[buf].modeline = false
  vim.bo[buf].buflisted = false
  vim.api.nvim_buf_set_name(buf, "dit://" .. kind .. "/" .. context.environment_id .. "/" .. buf)
  vim.api.nvim_buf_set_var(buf, "lw_infra_context", context)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = modifiable == true
  return buf
end

return M
