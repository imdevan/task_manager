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

---Extract the `{name}` part of a feature header line ("" if none).
---@param line string
---@return string
function M.feature_name(line)
  local pat, caps = utils.compile_template(config.options.tokens.feature)
  local matches = { line:match(pat) }
  for i, cap in ipairs(caps) do
    if cap == "name" then return matches[i] or "" end
  end
  return ""
end

---Collect every feature in `bufnr` that references a feature file.
---@param bufnr integer
---@return table[]  { fn, lnum, link_lnum, link = parse_link result, name }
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
        result[#result + 1] = {
          fn = f.fn, lnum = f.lnum, link_lnum = l, link = link,
          name = M.feature_name(utils.get_line(bufnr, f.lnum)),
        }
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

---Rewrite the feature number of every fts token in `lines` to `fn`.  When
---`name` is given, the (first) feature header is renamed to it as well.
---@param lines string[]
---@param fn    integer
---@param name? string
---@return string[]
function M.renumber_lines(lines, fn, name)
  local renumber = require("task-manager.renumber")
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  renumber.set_feature_number(buf, fn)
  local out = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  if name and name ~= "" then
    for i, l in ipairs(out) do
      local t = parser.parse_line(l)
      if t and t.type == "feature" then
        out[i] = (l:match("^(%s*)") or "")
          .. utils.format_fts(config.options.tokens.feature, fn, nil, nil, name)
        break
      end
    end
  end
  vim.api.nvim_buf_delete(buf, { force = true })
  return out
end

---Synchronise feature-file names and contents with the feature numbers and
---names in `bufnr`.  Files whose number or slug no longer matches their
---feature are renamed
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
    local slug = e.name ~= "" and M.slugify(e.name) or e.link.slug
    if e.link.num ~= e.fn or e.link.slug ~= slug then
      local r = {
        fn = e.fn, link_lnum = e.link_lnum, name = e.name,
        renamed = e.link.slug ~= slug,
        old_rel = e.link.rel, new_rel = M.rel_path(e.fn, slug),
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
      local lines = M.renumber_lines(vim.fn.readfile(r.new), r.fn, r.renamed and r.name or nil)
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

-- ---------------------------------------------------------------------------
-- Lookup / IO helpers
-- ---------------------------------------------------------------------------

---Absolute path of the feature file referenced by collect() entry `e`.
---@param bufnr integer
---@param e     table
---@return string|nil
function M.entry_path(bufnr, e)
  local base = M.base_dir(bufnr)
  return base and (base .. "/" .. e.link.rel) or nil
end

---collect() entry (plus `.path`) for feature number `fn`, or nil when that
---feature is inline.
---@param bufnr integer
---@param fn    integer
---@return table|nil
function M.entry_for(bufnr, fn)
  for _, e in ipairs(M.collect(bufnr)) do
    if e.fn == fn then
      e.path = M.entry_path(bufnr, e)
      return e
    end
  end
  return nil
end

---collect() entry for the feature whose header is at `lnum`, or nil.
---@param bufnr integer
---@param lnum  integer
---@return table|nil
function M.entry_at_header(bufnr, lnum)
  for _, e in ipairs(M.collect(bufnr)) do
    if e.lnum == lnum then
      e.path = M.entry_path(bufnr, e)
      return e
    end
  end
  return nil
end

-- Disk-read cache: path -> { key = "<mtime>:<size>", lines = string[] }
local _read_cache = {}

---Lines of `path`, taken from its loaded buffer when there is one (so unsaved
---edits are seen), else from disk.  Missing files yield {}.
---@param path string
---@return string[]
function M.read_lines(path)
  local b = loaded_buf(path)
  if b then return vim.api.nvim_buf_get_lines(b, 0, -1, false) end
  local st = uv.fs_stat(path)
  if not st then return {} end
  local key = st.mtime.sec .. "." .. st.mtime.nsec .. ":" .. st.size
  local c = _read_cache[path]
  if c and c.key == key then return vim.deepcopy(c.lines) end
  local lines = vim.fn.readfile(path)
  _read_cache[path] = { key = key, lines = lines }
  return vim.deepcopy(lines)
end

---Lines of a feature file minus its leading feature header and any blank
---lines directly after it.
---@param path string
---@return string[]
function M.read_body(path)
  local lines = M.read_lines(path)
  local i = 1
  local t = lines[1] and parser.parse_line(lines[1])
  if t and t.type == "feature" then i = 2 end
  while lines[i] and not lines[i]:match("%S") do i = i + 1 end
  local body = {}
  for j = i, #lines do body[#body + 1] = lines[j] end
  return body
end

---Delete the feature file at `path` (and wipe its buffer).  Refuses, with a
---warning, when its buffer has unsaved changes unless `force` is set.
---@param path   string
---@param force? boolean
---@return boolean  true if deleted (or already absent)
function M.delete_file(path, force)
  local b = loaded_buf(path) or (vim.fn.bufnr(path) ~= -1 and vim.fn.bufnr(path) or nil)
  if b and not force and vim.api.nvim_buf_is_loaded(b) and vim.bo[b].modified then
    vim.notify("task-manager: " .. vim.fs.basename(path) .. " has unsaved changes; not deleted",
      vim.log.levels.WARN)
    return false
  end
  if b then pcall(vim.api.nvim_buf_delete, b, { force = true }) end
  _read_cache[path] = nil
  if exists(path) then os.remove(path) end
  return true
end

---Resolve the spec file inside plan directory `plan`: the basename of
---`config.spec` when it names a .md file, else the first existing of
---plan/tasks/spec.md (default tasks.md).
---@param plan string
---@return string
function M.spec_path(plan)
  local spec = config.options.spec or "plan/tasks.md"
  if spec:match("%.md$") then return plan .. "/" .. vim.fs.basename(spec) end
  for _, n in ipairs({ "plan", "tasks", "spec" }) do
    if exists(plan .. "/" .. n .. ".md") then return plan .. "/" .. n .. ".md" end
  end
  return plan .. "/tasks.md"
end

---Show `path` in the current window, reusing its buffer when already loaded.
---@param path string
function M.open(path)
  local b = loaded_buf(path)
  if b then
    vim.api.nvim_set_current_buf(b)
  else
    vim.cmd("edit " .. vim.fn.fnameescape(path))
  end
end

---Write `bufnr` to disk (best effort, silent).
local function save(bufnr)
  vim.api.nvim_buf_call(bufnr, function() vim.cmd("silent! write") end)
end

-- ---------------------------------------------------------------------------
-- Adding features
-- ---------------------------------------------------------------------------

---Add a feature backed by its own file.
---Inserts the feature header (via the inline add) plus a link line into
---`bufnr`, then creates `<dir>/<features_dir>/<N>-<slug>.md`.
---When `bufnr` is itself a feature file (lives in `<plan>/<features_dir>/`),
---the feature is added to the spec file instead (right after the feature
---that references `bufnr`, or at the end), and the spec is saved unless it
---already had unsaved changes.
---@param bufnr integer
---@param lnum  integer  cursor line
---@param name  string
---@param dir?  string   base directory; defaults to the buffer's dir or the spec dir
---@return integer, string, integer  header line, absolute path of the new file, buffer the header went into
function M.add_feature(bufnr, lnum, name, dir)
  local add = require("task-manager.add")
  if not dir then
    local buf_dir = M.base_dir(bufnr)
    local plan = buf_dir and M.plan_dir_of_features_dir(buf_dir)
    if plan then
      local sbuf = vim.fn.bufadd(M.spec_path(plan))
      vim.fn.bufload(sbuf)
      local was_modified = vim.bo[sbuf].modified
      local own = vim.fs.basename(vim.api.nvim_buf_get_name(bufnr))
      local at = utils.line_count(sbuf)
      for _, e in ipairs(M.collect(sbuf)) do
        if vim.fs.basename(e.link.rel) == own then at = e.lnum end
      end
      local insert_at, path = M.add_feature(sbuf, at, name, plan)
      if not was_modified then save(sbuf) end
      return insert_at, path, sbuf
    end
    dir = buf_dir or spec_dir()
  end

  local insert_at = add.add_feature(bufnr, lnum, name)
  local fn   = parser.parse_line(utils.get_line(bufnr, insert_at)).fn
  local rel  = M.rel_path(fn, M.slugify(name))
  local path = dir .. "/" .. rel

  vim.api.nvim_buf_set_lines(bufnr, insert_at, insert_at, false, { M.link_line(rel) })

  if not exists(path) then
    vim.fn.mkdir(vim.fs.dirname(path), "p")
    local header = utils.format_fts(config.options.tokens.feature, fn, nil, nil, name)
    vim.fn.writefile({ header, "" }, path)
  end
  return insert_at, path, bufnr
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
    M.open(path)
    vim.api.nvim_win_set_cursor(0, { vim.api.nvim_buf_line_count(0), 0 })
  end)
end

-- ---------------------------------------------------------------------------
-- Converting inline features
-- ---------------------------------------------------------------------------

---Line of the feature header for the feature containing `lnum`, or nil.
---@param bufnr integer
---@param lnum  integer
---@return integer|nil
local function header_lnum(bufnr, lnum)
  local ctx = parser.context_at(bufnr, lnum)
  if not ctx then return nil end
  if ctx.type == "feature" then return ctx.lnum end
  for _, t in ipairs(parser.build_index(bufnr)) do
    if t.type == "feature" and t.fn == ctx.fn and t.lnum <= lnum then return t.lnum end
  end
  return nil
end

---Move the inline feature containing `lnum` into its own feature file,
---replacing its body in `bufnr` with a link line.  Trailing blank lines and
---`---` separators stay in `bufnr`.
---@param bufnr integer
---@param lnum  integer  any line inside the feature
---@param opts? { move_body?: boolean }  move_body=false creates a file with only the header
---@return string|nil  absolute path of the created file
function M.to_file(bufnr, lnum, opts)
  opts = opts or {}
  local hl = header_lnum(bufnr, lnum)
  if not hl then return nil end
  local function warn(msg) vim.notify("task-manager: " .. msg, vim.log.levels.WARN) end

  if M.entry_at_header(bufnr, hl) then return warn("feature already has a feature file") end
  local base = M.base_dir(bufnr)
  if not base then return warn("buffer has no file name") end
  if M.plan_dir_of_features_dir(base) then return warn("already inside a feature file") end

  local header = utils.get_line(bufnr, hl)
  local fn   = parser.parse_line(header).fn
  local rel  = M.rel_path(fn, M.slugify(M.feature_name(header)))
  local path = base .. "/" .. rel
  if exists(path) then return warn(rel .. " already exists") end

  -- Body: up to the next feature header, minus trailing blanks / separators.
  local last = utils.line_count(bufnr)
  for _, t in ipairs(parser.build_index(bufnr)) do
    if t.type == "feature" and t.lnum > hl then last = t.lnum - 1; break end
  end
  while last > hl do
    local l = utils.get_line(bufnr, last)
    if l:match("%S") and not l:match("^%s*---%s*$") then break end
    last = last - 1
  end
  if opts.move_body == false then last = hl end

  local body = vim.api.nvim_buf_get_lines(bufnr, hl, last, false)
  while body[1] and not body[1]:match("%S") do table.remove(body, 1) end

  local file_lines = { (header:gsub("^%s+", "")) }
  if #body == 0 then file_lines[2] = "" end
  vim.list_extend(file_lines, body)

  vim.fn.mkdir(vim.fs.dirname(path), "p")
  vim.fn.writefile(file_lines, path)
  vim.api.nvim_buf_set_lines(bufnr, hl, last, false, { M.link_line(rel) })
  return path
end

---Convert the feature under the cursor into a feature file.
function M.to_file_cursor()
  local path = M.to_file(vim.api.nvim_get_current_buf(), utils.cursor_line())
  if path then vim.notify("task-manager: created " .. vim.fn.fnamemodify(path, ":~:.")) end
end

---Change the line at `lnum` into a feature backed by a feature file.  An
---existing inline feature is converted (body moved into the file); any other
---line is changed to a feature header and gets a header-only file.
---@param bufnr integer
---@param lnum  integer
---@return string|nil  path of the created file
function M.change_to_feature_file(bufnr, lnum)
  local t = parser.parse_line(utils.get_line(bufnr, lnum))
  if t and t.type == "feature" then return M.to_file(bufnr, lnum) end
  require("task-manager.change").changeTo_feature(bufnr, lnum)
  t = parser.parse_line(utils.get_line(bufnr, lnum))
  if not t or t.type ~= "feature" then return nil end
  return M.to_file(bufnr, lnum, { move_body = false })
end

function M.change_to_feature_file_cursor()
  M.change_to_feature_file(vim.api.nvim_get_current_buf(), utils.cursor_line())
end

-- ---------------------------------------------------------------------------
-- Adding tasks / subtasks to a referenced feature file
-- ---------------------------------------------------------------------------

---If the cursor context at `lnum` is the header (or link) of a file-backed
---feature, return the path of that feature file.
---@param bufnr integer
---@param lnum  integer
---@return string|nil
function M.redirect_path(bufnr, lnum)
  local ctx = parser.context_at(bufnr, lnum)
  if not ctx or ctx.type ~= "feature" then return nil end
  local e = M.entry_at_header(bufnr, ctx.lnum)
  return e and e.path or nil
end

---Open the feature file `path` and append a new task / subtask named `name`
---after its last non-blank line.
---@param path string
---@param kind "task"|"subtask"
---@param name string
---@return integer|nil  line of the new item in the feature file buffer
function M.add_to_file(path, kind, name)
  local add = require("task-manager.add")
  M.open(path)
  local fb = vim.api.nvim_get_current_buf()
  local last = utils.line_count(fb)
  while last > 1 and not utils.get_line(fb, last):match("%S") do last = last - 1 end
  local at = add["add_" .. kind](fb, last + 1, name)
  if not at then
    vim.notify("task-manager: no task in " .. vim.fs.basename(path) .. " to add a subtask under",
      vim.log.levels.WARN)
    return nil
  end
  vim.api.nvim_win_set_cursor(0, { at, 0 })
  return at
end

-- ---------------------------------------------------------------------------
-- Aggregation across feature files
-- ---------------------------------------------------------------------------

---fts index of an in-memory list of lines.
---@param lines string[]
---@return table[]
local function index_lines(lines)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  local idx = parser.build_index(buf)
  vim.api.nvim_buf_delete(buf, { force = true })
  return idx
end

---Every fts token of `bufnr` in document order, with the tasks/subtasks of
---referenced feature files spliced in at their link line.
---Each entry: { token, lnum, line, pos, path? }.  `path` is set for entries
---that live in a feature file (`lnum` is then a line in that file); `pos` is
---the position in `bufnr` (link line + 0.5 for file entries).  File entries
---take the feature number of the spec feature that references them.
---@param bufnr integer
---@return table[]
function M.aggregate(bufnr)
  local entries = {}
  for _, t in ipairs(parser.build_index(bufnr)) do
    entries[#entries + 1] = {
      token = t, lnum = t.lnum, pos = t.lnum, line = utils.get_line(bufnr, t.lnum),
    }
  end
  if M.base_dir(bufnr) then
    for _, e in ipairs(M.collect(bufnr)) do
      local path  = M.entry_path(bufnr, e)
      local lines = M.read_lines(path)
      for _, t in ipairs(index_lines(lines)) do
        if t.type ~= "feature" then
          t.fn = e.fn
          entries[#entries + 1] = {
            token = t, lnum = t.lnum, pos = e.link_lnum + 0.5, line = lines[t.lnum], path = path,
          }
        end
      end
    end
  end
  for i, en in ipairs(entries) do en.seq = i end
  table.sort(entries, function(a, b)
    if a.pos ~= b.pos then return a.pos < b.pos end
    return a.seq < b.seq
  end)
  return entries
end

---Move the cursor to aggregate entry `en`, opening its feature file if needed.
---@param en table
function M.jump(en)
  if en.path then
    M.open(en.path)
    vim.api.nvim_win_set_cursor(0, { en.lnum, 0 })
  else
    utils.set_cursor_line(en.lnum)
  end
end

return M
