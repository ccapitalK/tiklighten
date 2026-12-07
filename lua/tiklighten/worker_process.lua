--- tiktoken worker process management for tiklighten.
---
--- Owns the long-lived worker job and the JSON request/response protocol.
--- Buffer updates (which use `request` for async sub-token work) live in
--- buffer.lua.

local cfg = require("tiklighten.config")

local M = {}

local function handle_response(state, line)
  local ok, msg = pcall(vim.fn.json_decode, line)
  if not ok or type(msg) ~= "table" then
    return
  end
  local cb = state.pending[msg.id]
  if cb then
    state.pending[msg.id] = nil
    cb(msg.tokens or {}, msg.error)
  end
end

local function worker_bin(state)
  return state.config.worker_bin or (cfg.repo_root() .. "/tl_backend_process/target/release/tl_backend_process")
end

--- Send a JSON request to the tiktoken worker and register a callback.
--- @param state table plugin state
--- @param data table request fields (id is added)
--- @param cb fun(tokens: table, err: string|nil)
function M.request(state, data, cb)
  if not state.job then
    return false
  end
  local id = state.next_id
  state.next_id = id + 1
  state.pending[id] = cb
  data.id = id
  local payload = vim.fn.json_encode(data)
  return vim.fn.chansend(state.job, payload .. "\n") > 0
end

function M.start_server(state)
  local bin = worker_bin(state)
  if vim.fn.filereadable(bin) ~= 1 then
    if not state.worker_warned then
      state.worker_warned = true
      vim.notify(
        "tiklighten: worker binary not found at " .. bin .. "; run :TiklightenBuild",
        vim.log.levels.WARN
      )
    end
    return false
  end
  local job
  -- Ignore events from a worker that has since been replaced by setup().
  local function is_current()
    return state.job == job
  end
  job = vim.fn.jobstart({ bin }, {
    -- NOT stdout_buffered: that would hold stdout until the worker exits.
    -- Stream it and split into lines ourselves.
    stdout_buffered = false,
    on_stdout = (function()
      local lines = { "" }
      return function(_, data)
        if not is_current() then
          return
        end
        data = data or {}
        if #data == 0 then
          return
        end
        lines[#lines] = lines[#lines] .. data[1]
        for i = 2, #data do
          lines[#lines + 1] = data[i]
        end
        while #lines > 1 do
          local line = table.remove(lines, 1)
          if line ~= "" then
            handle_response(state, line)
          end
        end
      end
    end)(),
    on_stderr = function(_, data)
      if not is_current() then
        return
      end
      for _, line in ipairs(data) do
        if line ~= "" then
          vim.notify("tiklighten: " .. line, vim.log.levels.WARN)
        end
      end
    end,
    on_exit = function()
      if not is_current() then
        return
      end
      state.job = nil
      state.pending = {}
    end,
  })
  if job <= 0 then
    vim.notify("tiklighten: failed to start worker", vim.log.levels.ERROR)
    return false
  end
  state.job = job
  state.worker_warned = false
  return true
end

function M.stop(state)
  if state.job then
    vim.fn.jobstop(state.job)
  end
end

return M
