-- Async local lw invocation. No shell, no database URLs, no credential values.
local M = {}
local MAX_STDOUT = 8 * 1024 * 1024
local function append(t, ...)
  for _, value in ipairs({ ... }) do t[#t + 1] = value end
end

function M.new(opts)
  local path = opts.lw_path or vim.fn.exepath("lw")
  if path == "" and opts.project_roots then
    return {opts=opts, run=function(_, _, _, callback) callback(nil, "LW_UNAVAILABLE") end}
  end
  assert(type(path) == "string" and path:sub(1, 1) == "/", "lw_path must be absolute")
  local self = { opts = opts, path = path }
  function self:run(args, options, callback)
    options = options or {}
    local argv = { self.path }
    if options.main and self.opts.main_authority_file and self.opts.main_authority_sha256 then
      append(argv, "--main-authority-file", self.opts.main_authority_file,
        "--main-authority-sha256", self.opts.main_authority_sha256)
      if options.main_read and self.opts.main_access_file and self.opts.main_access_sha256 then
        append(argv, "--main-access-file", self.opts.main_access_file,
          "--main-access-sha256", self.opts.main_access_sha256)
      end
    end
    for _, value in ipairs(args) do
      assert(type(value) == "string" and not value:find("%z"), "invalid argv")
      argv[#argv + 1] = value
    end
    if options.admissions and self.opts.admissions then
      append(argv, "--admissions", self.opts.admissions)
    end
    if options.read and self.opts.access_file and self.opts.approval_sha256 then
      append(argv, "--access-file", self.opts.access_file,
        "--approval-sha256", self.opts.approval_sha256)
    end
    append(argv, "--json")
    local env = {}
    for _, key in ipairs({ "PATH", "HOME", "USER", "LOGNAME", "TMPDIR" }) do
      if vim.env[key] then env[key] = vim.env[key] end
    end
    env.LC_ALL = "C"
    local chunks, total, overflow, cancelled, process = {}, 0, false, false, nil
    local function kill()
      if process then pcall(function() process:kill(15) end) end
    end
    local function output(err, data)
      if cancelled or overflow then return end
      if err then overflow = true; kill(); return end
      if data then
        total = total + #data
        if total > MAX_STDOUT then
          overflow = true; chunks = {}; kill()
        else
          chunks[#chunks + 1] = data
        end
      end
    end
    local partial = ""
    local function progress(err, data)
      if cancelled or err or not data or not options.progress then return end
      local chunk = partial .. data
      for line in chunk:gmatch("([^\n]+)\n") do
        local stage = line:match("^DIT_JDBC ([A-Z]+ ?%d?%d?)$")
        if stage then vim.schedule(function()
          if not cancelled then options.progress(stage) end
        end) end
      end
      partial = chunk:match("([^\n]*)$") or ""
      if #partial > 48 then partial = "" end
    end
    local ok, handle = pcall(vim.system, argv, {
      text = false, stdin = options.stdin or false, clear_env = true, env = env,
      timeout = options.timeout_ms or self.opts.timeout_ms or 90000,
      stdout = output, stderr = progress,
    }, function(result)
      vim.schedule(function()
        if cancelled then return end
        if overflow then callback(nil, "LOCAL_OUTPUT_LIMIT"); return end
        local raw = table.concat(chunks)
        chunks = {}
        local decoded, value = pcall(vim.json.decode, raw)
        if not decoded or type(value) ~= "table" or type(value.schema) ~= "string" then
          callback(nil, result.code == 124 and "LOCAL_TIMEOUT" or "LOCAL_RESPONSE_INVALID")
          return
        end
        callback(value, nil, result.code)
      end)
    end)
    if not ok then
      vim.schedule(function() if not cancelled then callback(nil, "LOCAL_EXEC_FAILED") end end)
    else
      process = handle
      if overflow then kill() end
    end
    return function()
      cancelled = true
      chunks = {}
      kill()
    end
  end
  return self
end
return M
