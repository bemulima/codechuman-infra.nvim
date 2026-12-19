local M = {}

-- A port, never a URL or command from the project. No curl config, proxies or redirects.
function M.local_ui(port, done)
  if type(port) ~= "number" or port % 1 ~= 0 or port < 1 or port > 65535 then
    return done("WEB_INVALID_PORT")
  end
  local url = ("http://127.0.0.1:%d/"):format(port)
  local cancelled = false
  local ok, job = pcall(vim.system, {
    "curl", "-q", "--noproxy", "*", "--max-time", "3", "--silent", "--output", "/dev/null",
    "--write-out", "%{http_code} %{content_type}", url,
  }, { clear_env=true, env={PATH=vim.env.PATH}, timeout=4000 }, vim.schedule_wrap(function(result)
    if cancelled then return end
    local response = vim.trim(result.stdout or ""):lower()
    if result.code ~= 0 or (response ~= "200 text/html" and not response:match("^200 text/html%s*;")) then
      return done("WEB_HTML_UNAVAILABLE")
    end
    local launched, handle = pcall(vim.ui.open, url)
    if not launched or not handle then return done("WEB_BROWSER_FAILED") end
    done()
  end))
  if not ok then return done("WEB_CURL_UNAVAILABLE") end
  return function()
    cancelled = true
    pcall(job.kill, job, 15)
  end
end

function M.open(client, row, done)
  local cancelled, stop
  local cancel = client:run({"registry","web","--env",row.environment_id,
    "--connection",row.connection_id,"--generation",row.generation},
    {admissions=true,main=true},function(value, err, code)
      if cancelled then return end
      if err then return done(err) end
      if value.schema == "dit-error.v1" then return done(value.code or "WEB_BLOCKED") end
      if code ~= 0 or value.schema ~= "dit-web.v1" or value.engine ~= row.engine
          or value.environment_id ~= row.environment_id or value.generation ~= row.generation
          or value.connection_id ~= row.connection_id then return done("WEB_REFRESH_REQUIRED") end
      stop = M.local_ui(value.port, done)
    end)
  return function()
    cancelled = true
    if stop then stop() elseif cancel then cancel() end
  end
end
return M
