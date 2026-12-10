-- Feature files: each feature can live in its own markdown file under
-- `<spec dir>/<features_dir>/<N>-<slug>.md`, referenced from the spec
-- (tasks.md) by a link line directly beneath the feature header:
--
--   ## Feature 3: Add feature file
--   [3-add-feature-file.md](features/3-add-feature-file.md)
--
-- Whenever feature numbers change in the spec (add / remove / move / sort /
-- renumber), `sync` renames the referenced files to match and rewrites the
-- feature number inside each file.
local utils    = require("task-manager.utils")
local config   = require("task-manager.config")
local parser   = require("task-manager.parser")

local M = {}

local uv = vim.uv or vim.loop

---Turn a feature name into a file-name-safe slug.
---@param name string
---@return string
function M.slugify(name)
  local s = name:lower():gsub("[^%w]+", "-"):gsub("^%-+", ""):gsub("%-+$", "")
  return s ~= "" and s or "feature"
end

---Relative (to the spec file) path of the feature file for `fn` / `slug`.
---@param fn   integer
---@param slug string
---@return string
function M.rel_path(fn, slug)
  return config.options.features_dir .. "/" .. fn .. "-" .. slug .. ".md"
end

---Build the reference line inserted into the spec under the feature header.
---@param rel string  path relative to the spec file
---@return string
function M.link_line(rel)
  return "[" .. vim.fs.basename(rel) .. "](" .. rel .. ")"
end

---Parse a feature-file reference out of `line`.
---@param line string
---@return table|nil  { num = integer, slug = string, rel = string }
function M.parse_link(line)
  local dir = vim.pesc(config.options.features_dir)
  local num, slug = line:match("%]%(" .. dir .. "/(%d+)%-([^%)/]-)%.md%)")
  if not num then return nil end
  return { num = tonumber(num), slug = slug, rel = M.rel_path(tonumber(num), slug) }
end

---Directory that feature-file links in `bufnr` are relative to: the buffer's
---own directory, or nil for unnamed buffers.
---@param bufnr integer
---@return string|nil
function M.base_dir(bufnr)
  local name = vim.api.nvim_buf_get_name(bufnr)
  if name == "" then return nil end
  return vim.fs.dirname(name)
end

---If `dir` is itself a features directory (ends in `/<features_dir>`),
---return its parent plan directory; otherwise nil.
---@param dir string
---@return string|nil
function M.plan_dir_of_features_dir(dir)
  local suffix = "/" .. config.options.features_dir:gsub("/+$", "")
  dir = dir:gsub("/+$", "")
  if vim.endswith(dir, suffix) then
    return dir:sub(1, #dir - #suffix)
  end
  return nil
end

---Fallback base directory: the directory of config.spec under cwd.
---@return string
local function spec_dir()
  local spec = config.options.spec or "plan/tasks.md"
  local abs  = vim.startswith(spec, "/") and spec or (vim.fn.getcwd() .. "/" .. spec)
  if not abs:match("%.md$") then return (abs:gsub("/$", "")) end
  return vim.fs.dirname(abs)
end

---Collect every feature in `bufnr` that references a feature file.
---@param bufnr integer
---@return table[]  { fn, lnum, link_lnum, link = parse_link result }
function M.collect(bufnr)
  local index = parser.build_index(bufnr)
  local total = utils.line_count(bufnr)
  local result = {}
  local features = {}
  for _, t in ipairs(index) do
    if t.type == "feature" then features[#features + 1] = t end
  end
  for i, f in ipairs(features) do
    local stop = features[i + 1] and (features[i + 1].lnum - 1) or total
    for l = f.lnum + 1, stop do
      local link = M.parse_link(utils.get_line(bufnr, l))
      if link then
        result[#result + 1] = { fn = f.fn, lnum = f.lnum, link_lnum = l, link = link }
        break
      end
    end
  end
  return result
end

local function exists(path)
  return uv.fs_stat(path) ~= nil
end

---Return the loaded buffer for `path`, if any.
local function loaded_buf(path)
  local b = vim.fn.bufnr(path)
  if b ~= -1 and vim.api.nvim_buf_is_loaded(b) then return b end
  return nil
end

---Rewrite the feature number of every fts token in `lines` to `fn`.
---@param lines string[]
---@param fn    integer
---@return string[]
function M.renumber_lines(lines, fn)
  local renumber = require("task-manager.renumber")
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  renumber.set_feature_number(buf, fn)
  local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  vim.api.nvim_buf_delete(buf, { force = true })
  return out
end

---Synchronise feature-file names and contents with the feature numbers in
---`bufnr`.  Files whose number no longer matches their feature are renamed
---(two-phase, so swaps don't collide), their internal fts numbers rewritten,
---and the link line in `bufnr` updated.  No-op for unnamed buffers.
---@param bufnr integer
---@return integer  number of files renamed
function M.sync(bufnr)
  local base = M.base_dir(bufnr)
  if not base then return 0 end

  local pending = {}
  local olds = {}
  for _, e in ipairs(M.collect(bufnr)) do
    if e.link.num ~= e.fn then
      local r = {
        fn = e.fn, link_lnum = e.link_lnum,
        old_rel = e.link.rel, new_rel = M.rel_path(e.fn, e.link.slug),
      }
      r.old = base .. "/" .. r.old_rel
      r.new = base .. "/" .. r.new_rel
      pending[#pending + 1] = r
      olds[r.old] = true
    end
  end
  if #pending == 0 then return 0 end

  -- Validate: source present, target free (or being vacated), buffer not dirty.
  local renames = {}
  for _, r in ipairs(pending) do
    local b = loaded_buf(r.old)
    if not exists(r.old) then
      -- File missing: just fix the link so the spec stays consistent.
      r.missing = true
      renames[#renames + 1] = r
    elseif exists(r.new) and not olds[r.new] then
      vim.notify("task-manager: cannot rename " .. r.old_rel .. " → " .. r.new_rel
        .. " (target exists)", vim.log.levels.WARN)
    elseif b and vim.bo[b].modified then
      vim.notify("task-manager: " .. r.old_rel .. " has unsaved changes; not renamed",
        vim.log.levels.WARN)
    else
      r.buf = b
      renames[#renames + 1] = r
    end
  end

  -- Phase 1: move every source out of the way.
  for i, r in ipairs(renames) do
    if not r.missing then
      r.tmp = r.old .. ".tm-rename-" .. i
      assert(uv.fs_rename(r.old, r.tmp))
    end
  end

  -- Phase 2: move into place and rewrite contents.
  local count = 0
  for _, r in ipairs(renames) do
    if not r.missing then
      assert(uv.fs_rename(r.tmp, r.new))
      local lines = M.renumber_lines(vim.fn.readfile(r.new), r.fn)
      vim.fn.writefile(lines, r.new)
      if r.buf then
        vim.api.nvim_buf_set_name(r.buf, r.new)
        vim.api.nvim_buf_call(r.buf, function() vim.cmd("silent! edit!") end)
      end
      count = count + 1
    end
    local line = utils.get_line(bufnr, r.link_lnum)
    local old_base = vim.fs.basename(r.old_rel)
    local new_base = vim.fs.basename(r.new_rel)
    line = line:gsub("%f[%w]" .. vim.pesc(old_base), (new_base:gsub("%%", "%%%%")))
    utils.set_line(bufnr, r.link_lnum, line)
  end
  return count
end

---Add a feature backed by its own file.
---Inserts the feature header (via the inline add) plus a link line into
---`bufnr`, then creates `<dir>/<features_dir>/<N>-<slug>.md`.
---When `bufnr` is itself a feature file (lives in `<plan>/<features_dir>/`),
---the new file is created alongside it rather than in a nested
---`<features_dir>/<features_dir>/`, and the link is relative to that buffer.
---@param bufnr integer
---@param lnum  integer  cursor line
---@param name  string
---@param dir?  string   base directory; defaults to the buffer's dir or the spec dir
---@return integer, string  header line in bufnr, absolute path of the new file
function M.add_feature(bufnr, lnum, name, dir)
  local add = require("task-manager.add")
  local in_features_dir = false
  if not dir then
    local buf_dir = M.base_dir(bufnr)
    local plan = buf_dir and M.plan_dir_of_features_dir(buf_dir)
    if plan then
      dir, in_features_dir = plan, true
    else
      dir = buf_dir or spec_dir()
    end
  end

  local insert_at = add.add_feature(bufnr, lnum, name)
  local fn   = parser.parse_line(utils.get_line(bufnr, insert_at)).fn
  local rel  = M.rel_path(fn, M.slugify(name))
  local path = dir .. "/" .. rel
  -- Link relative to the buffer it is inserted into.
  local link_rel = in_features_dir and vim.fs.basename(rel) or rel

  vim.api.nvim_buf_set_lines(bufnr, insert_at, insert_at, false, { M.link_line(link_rel) })

  if not exists(path) then
    vim.fn.mkdir(vim.fs.dirname(path), "p")
    local header = utils.format_fts(config.options.tokens.feature, fn, nil, nil, name)
    vim.fn.writefile({ header, "" }, path)
  end
  return insert_at, path
end

---Prompt for a name and add a file-backed feature, then open the new file.
---Falls back to the inline add when `feature_files` is disabled.
function M.add_feature_cursor()
  if not config.options.feature_files then
    return require("task-manager.add").add_feature_cursor()
  end
  local bufnr = vim.api.nvim_get_current_buf()
  local lnum  = utils.cursor_line()
  vim.ui.input({ prompt = "Feature name: " }, function(name)
    if not name or name == "" then return end
    local _, path = M.add_feature(bufnr, lnum, name)
    vim.cmd("edit " .. vim.fn.fnameescape(path))
    vim.api.nvim_win_set_cursor(0, { vim.api.nvim_buf_line_count(0), 0 })
  end)
end

return M
