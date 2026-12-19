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
      kind = row.kind, state = row.state, access_status = row.access_status,
      generation = generation,
    }
  end
  table.sort(resources, function(a, b)
    return table.concat({ a.environment_id, a.engine, a.resource, a.connection_id }, "/")
      < table.concat({ b.environment_id, b.engine, b.resource, b.connection_id }, "/")
  end)
  return resources
end

function M.tree(resources, filter, collapsed)
  local lines = { "Codechuman Infrastructure", "READ ONLY | local inspection",
    "Enter: open  r: refresh  h/l: fold  q: close", "" }
  local nodes, groups, order = {}, {}, {}
  local function line(text, node)
    lines[#lines + 1] = text
    nodes[#lines] = node
  end
  for _, r in ipairs(resources) do
    if not filter or r.environment_id == filter then
      local group = groups[r.environment_id]
      if not group then
        group = { env = r.environment_id, project = r.project, engines = {}, order = {} }
        groups[r.environment_id] = group
        order[#order + 1] = r.environment_id
      end
      if not group.engines[r.engine] then
        group.engines[r.engine] = {}
        group.order[#group.order + 1] = r.engine
      end
      table.insert(group.engines[r.engine], r)
    end
  end
  for _, id in ipairs(order) do
    local g = groups[id]
    line((collapsed[id] and "> " or "v ") .. (id == "main" and "MAIN" or g.project)
      .. " [" .. id .. "]", { kind = "group", key = id, environment_id = id })
    if not collapsed[id] then
      for _, engine in ipairs(g.order) do
        local key = id .. "/" .. engine
        line("  " .. (collapsed[key] and "> " or "v ") .. engines[engine],
          { kind = "group", key = key, environment_id = id })
        if not collapsed[key] then
          for _, r in ipairs(g.engines[engine]) do
            line("    " .. r.resource .. " [" .. r.state .. "] " .. r.access_status,
              { kind = "resource", resource = r, environment_id = id })
          end
        end
      end
    end
  end
  if #order == 0 then line("No observed resources. Refresh or check admissions.", nil) end
  return lines, nodes
end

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
