local utils  = require("task-manager.utils")
local ff     = require("task-manager.feature_file")

local M = {}

---Parse a navigation target string like "3", "3.2", or "3.2.1"
---@param target string
---@return table|nil  { fn=N } or { fn=N, tn=M } or { fn=N, tn=M, sn=P }
local function parse_target(target)
  local parts = vim.split(target, ".", { plain = true })
  
  if #parts == 1 then
    local fn = tonumber(parts[1])
    if fn then
      return { type = "feature", fn = fn }
    end
  elseif #parts == 2 then
    local fn = tonumber(parts[1])
    local tn = tonumber(parts[2])
    if fn and tn then
      return { type = "task", fn = fn, tn = tn }
    end
  elseif #parts == 3 then
    local fn = tonumber(parts[1])
    local tn = tonumber(parts[2])
    local sn = tonumber(parts[3])
    if fn and tn and sn then
      return { type = "subtask", fn = fn, tn = tn, sn = sn }
    end
  end
  
  return nil
end

---Check if two tokens match (same type and numbers)
---@param token table
---@param target table
---@return boolean
local function tokens_match(token, target)
  if token.type ~= target.type then
    return false
  end
  
  if token.fn ~= target.fn then
    return false
  end
  
  if target.type == "task" or target.type == "subtask" then
    if token.tn ~= target.tn then
      return false
    end
  end
  
  if target.type == "subtask" then
    if token.sn ~= target.sn then
      return false
    end
  end
  
  return true
end

---Search aggregate entries of a given token type for text, return the first match or nil
---@param entries table[]  feature_file.aggregate() entries
---@param token_type string  "feature", "task", or "subtask"
---@param word string  case-insensitive search term
---@return table|nil
local function search_text(entries, token_type, word)
  local lower = word:lower()
  for _, en in ipairs(entries) do
    if en.token.type == token_type and en.line:lower():find(lower, 1, true) then
      return en
    end
  end
  return nil
end

---Find the first aggregate entry matching `target`.
local function find_token(entries, target)
  for _, en in ipairs(entries) do
    if tokens_match(en.token, target) then return en end
  end
  return nil
end

---Go to a specific feature, task, or subtask by number
---If the target is not found, try to fall back to the parent (task -> feature, subtask -> task)
---If target is non-numeric text, search features, then tasks, then subtasks for the word.
---Tasks/subtasks inside referenced feature files are searched too; jumping to
---one opens its feature file.
---@param bufnr integer
---@param target string  e.g. "3", "3.2", "3.2.1", or a search word
---@return boolean  true if found and jumped, false otherwise
function M.goto_target(bufnr, target)
  local entries = ff.aggregate(bufnr)
  local parsed = parse_target(target)
  if not parsed then
    -- Text search: features → tasks → subtasks
    for _, token_type in ipairs({ "feature", "task", "subtask" }) do
      local en = search_text(entries, token_type, target)
      if en then
        ff.jump(en)
        return true
      end
    end
    vim.notify(string.format("No match found for '%s'", target), vim.log.levels.WARN)
    return false
  end

  local en = find_token(entries, parsed)
  if en then
    ff.jump(en)
    return true
  end

  -- If not found, try fallback to parent
  if parsed.type == "subtask" then
    en = find_token(entries, { type = "task", fn = parsed.fn, tn = parsed.tn })
    if en then
      ff.jump(en)
      vim.notify(string.format("Subtask %d.%d.%d not found, jumped to task %d.%d",
        parsed.fn, parsed.tn, parsed.sn, parsed.fn, parsed.tn), vim.log.levels.INFO)
      return true
    end
    en = find_token(entries, { type = "feature", fn = parsed.fn })
    if en then
      ff.jump(en)
      vim.notify(string.format("Subtask %d.%d.%d and task %d.%d not found, jumped to feature %d",
        parsed.fn, parsed.tn, parsed.sn, parsed.fn, parsed.tn, parsed.fn), vim.log.levels.INFO)
      return true
    end
  elseif parsed.type == "task" then
    en = find_token(entries, { type = "feature", fn = parsed.fn })
    if en then
      ff.jump(en)
      vim.notify(string.format("Task %d.%d not found, jumped to feature %d",
        parsed.fn, parsed.tn, parsed.fn), vim.log.levels.INFO)
      return true
    end
  end

  vim.notify(string.format("Target %s not found", target), vim.log.levels.WARN)
  return false
end

---Prompt user for a target and jump to it
function M.goto_target_prompt()
  vim.ui.input({
    prompt = "Go to (# or #.# or #.#.#): ",
  }, function(input)
    if input and input ~= "" then
      M.goto_target(vim.api.nvim_get_current_buf(), input)
    end
  end)
end

local function is_incomplete(en)
  return en.token.type ~= "feature" and en.line:match("%[ %]") ~= nil
end

local function is_complete(en)
  return en.token.type ~= "feature" and en.line:match("%[x%]") ~= nil
end

---Jump to the next (dir=1) or previous (dir=-1) aggregate entry satisfying
---`pred`, relative to `start_line` (exclusive), optionally wrapping.
---Entries in referenced feature files sit just after their link line.
---@return boolean
local function step(bufnr, start_line, wrap, dir, pred)
  local list = {}
  for _, en in ipairs(ff.aggregate(bufnr)) do
    if pred(en) then list[#list + 1] = en end
  end
  if #list == 0 then return false end
  if dir > 0 then
    for _, en in ipairs(list) do
      if en.pos > start_line then ff.jump(en); return true end
    end
    if wrap then ff.jump(list[1]); return true end
  else
    for i = #list, 1, -1 do
      if list[i].pos < start_line then ff.jump(list[i]); return true end
    end
    if wrap then ff.jump(list[#list]); return true end
  end
  return false
end

---Go to the next incomplete (unchecked) task or subtask
---@param bufnr integer
---@param start_line integer  line to start searching from (exclusive)
---@param wrap boolean  whether to wrap around to the beginning
---@return boolean  true if found and jumped, false otherwise
function M.goto_next_incomplete(bufnr, start_line, wrap)
  return step(bufnr, start_line, wrap, 1, is_incomplete)
end

---Go to the previous incomplete (unchecked) task or subtask
---@param bufnr integer
---@param start_line integer  line to start searching from (exclusive)
---@param wrap boolean  whether to wrap around to the end
---@return boolean  true if found and jumped, false otherwise
function M.goto_prev_incomplete(bufnr, start_line, wrap)
  return step(bufnr, start_line, wrap, -1, is_incomplete)
end

---Go to the next incomplete entry from the cursor position (with wrapping)
function M.goto_next_incomplete_cursor()
  if not M.goto_next_incomplete(vim.api.nvim_get_current_buf(), utils.cursor_line(), true) then
    vim.notify("No incomplete tasks found", vim.log.levels.INFO)
  end
end

---Go to the previous incomplete entry from the cursor position (with wrapping)
function M.goto_prev_incomplete_cursor()
  if not M.goto_prev_incomplete(vim.api.nvim_get_current_buf(), utils.cursor_line(), true) then
    vim.notify("No incomplete tasks found", vim.log.levels.INFO)
  end
end

---Go to the next complete (checked) task or subtask
---@param bufnr integer
---@param start_line integer  line to start searching from (exclusive)
---@param wrap boolean  whether to wrap around to the beginning
---@return boolean  true if found and jumped, false otherwise
function M.goto_next_complete(bufnr, start_line, wrap)
  return step(bufnr, start_line, wrap, 1, is_complete)
end

---Go to the previous complete (checked) task or subtask
---@param bufnr integer
---@param start_line integer  line to start searching from (exclusive)
---@param wrap boolean  whether to wrap around to the end
---@return boolean  true if found and jumped, false otherwise
function M.goto_prev_complete(bufnr, start_line, wrap)
  return step(bufnr, start_line, wrap, -1, is_complete)
end

---Go to the next complete entry from the cursor position (with wrapping)
function M.goto_next_complete_cursor()
  if not M.goto_next_complete(vim.api.nvim_get_current_buf(), utils.cursor_line(), true) then
    vim.notify("No complete tasks found", vim.log.levels.INFO)
  end
end

---Go to the previous complete entry from the cursor position (with wrapping)
function M.goto_prev_complete_cursor()
  if not M.goto_prev_complete(vim.api.nvim_get_current_buf(), utils.cursor_line(), true) then
    vim.notify("No complete tasks found", vim.log.levels.INFO)
  end
end

return M
