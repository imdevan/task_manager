local ff       = require("task-manager.feature_file")
local move     = require("task-manager.move")
local remove   = require("task-manager.remove")
local renumber = require("task-manager.renumber")
local config   = require("task-manager.config")

local function get_lines(bufnr)
  return vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
end

local function exists(p) return (vim.uv or vim.loop).fs_stat(p) ~= nil end

-- Create a temp plan dir with a named spec buffer.
local function setup_plan(lines)
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir .. "/features", "p")
  local buf = vim.api.nvim_create_buf(false, false)
  vim.api.nvim_buf_set_name(buf, dir .. "/tasks.md")
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines or { "" })
  return dir, buf
end

local function write(path, lines) vim.fn.writefile(lines, path) end
local function read(path) return vim.fn.readfile(path) end

describe("feature_file", function()
  before_each(function() config.setup({}) end)

  describe("slugify", function()
    it("lowercases and dashes non-alphanumerics", function()
      assert.equals("add-feature-file", ff.slugify("Add feature file!"))
      assert.equals("feature", ff.slugify("!!!"))
    end)
  end)

  describe("parse_link", function()
    it("parses a features/ link", function()
      local l = ff.parse_link("[3-foo-bar.md](features/3-foo-bar.md)")
      assert.same({ num = 3, slug = "foo-bar", rel = "features/3-foo-bar.md" }, l)
    end)
    it("ignores other lines", function()
      assert.is_nil(ff.parse_link("- [ ] 1.1 [x](other/1-a.md)"))
    end)
  end)

  describe("add_feature", function()
    it("creates the file and inserts header + link", function()
      local dir, buf = setup_plan({ "## Feature 1: Alpha", "- [ ] 1.1 a" })
      local lnum, path = ff.add_feature(buf, 1, "Beta Gamma")
      assert.equals(dir .. "/features/2-beta-gamma.md", path)
      assert.is_true(exists(path))
      assert.same({ "## Feature 2: Beta Gamma", "" }, read(path))
      local lines = get_lines(buf)
      assert.equals("## Feature 2: Beta Gamma", lines[lnum])
      assert.equals("[2-beta-gamma.md](features/2-beta-gamma.md)", lines[lnum + 1])
    end)

    it("creates the features dir when missing", function()
      local dir = vim.fn.tempname()
      local buf = vim.api.nvim_create_buf(false, true)
      local _, path = ff.add_feature(buf, 1, "First", dir)
      assert.equals(dir .. "/features/1-first.md", path)
      assert.is_true(exists(path))
    end)

    it("targets the spec file when invoked from a feature file", function()
      local dir = vim.fn.tempname()
      vim.fn.mkdir(dir .. "/features", "p")
      write(dir .. "/tasks.md", {
        "## Feature 1: Alpha",
        "[1-alpha.md](features/1-alpha.md)",
        "",
        "## Feature 2: Gamma",
        "[2-gamma.md](features/2-gamma.md)",
      })
      write(dir .. "/features/1-alpha.md", { "## Feature 1: Alpha" })
      write(dir .. "/features/2-gamma.md", { "## Feature 2: Gamma" })
      local buf = vim.api.nvim_create_buf(false, false)
      vim.api.nvim_buf_set_name(buf, dir .. "/features/1-alpha.md")
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "## Feature 1: Alpha", "- [ ] 1.1 a" })
      local lnum, path, sbuf = ff.add_feature(buf, 2, "Beta")
      assert.equals(dir .. "/features/2-beta.md", path)
      assert.is_true(exists(path))
      assert.is_false(exists(dir .. "/features/features"))
      -- feature file untouched
      assert.same({ "## Feature 1: Alpha", "- [ ] 1.1 a" }, get_lines(buf))
      -- inserted after Alpha in the spec, Gamma pushed down, spec saved
      assert.equals(dir .. "/tasks.md", vim.api.nvim_buf_get_name(sbuf))
      assert.equals("## Feature 2: Beta", get_lines(sbuf)[lnum])
      assert.equals("[2-beta.md](features/2-beta.md)", get_lines(sbuf)[lnum + 1])
      assert.truthy(vim.tbl_contains(read(dir .. "/tasks.md"), "[3-gamma.md](features/3-gamma.md)"))
      assert.is_true(exists(dir .. "/features/3-gamma.md"))
    end)

    it("handles a nested features_dir setting", function()
      config.setup({ features_dir = "docs/features" })
      local dir = vim.fn.tempname()
      vim.fn.mkdir(dir .. "/docs/features", "p")
      local buf = vim.api.nvim_create_buf(false, false)
      vim.api.nvim_buf_set_name(buf, dir .. "/docs/features/1-alpha.md")
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "## Feature 1: Alpha" })
      local _, path, sbuf = ff.add_feature(buf, 1, "Beta")
      assert.equals(dir .. "/docs/features/1-beta.md", path)
      assert.equals(dir .. "/tasks.md", vim.api.nvim_buf_get_name(sbuf))
      assert.is_true(exists(dir .. "/tasks.md"))
    end)

    it("renames files of features pushed down by the insert", function()
      local dir, buf = setup_plan({
        "## Feature 1: Alpha",
        "[1-alpha.md](features/1-alpha.md)",
        "",
        "## Feature 2: Beta",
        "[2-beta.md](features/2-beta.md)",
      })
      write(dir .. "/features/1-alpha.md", { "## Feature 1: Alpha" })
      write(dir .. "/features/2-beta.md", { "## Feature 2: Beta", "- [x] 2.1 done" })
      ff.add_feature(buf, 1, "New")
      assert.is_true(exists(dir .. "/features/2-new.md"))
      assert.is_true(exists(dir .. "/features/3-beta.md"))
      assert.is_false(exists(dir .. "/features/2-beta.md"))
      assert.same({ "## Feature 3: Beta", "- [x] 3.1 done" }, read(dir .. "/features/3-beta.md"))
      assert.truthy(vim.tbl_contains(get_lines(buf), "[3-beta.md](features/3-beta.md)"))
    end)
  end)

  describe("sync", function()
    it("swaps file names when features are moved", function()
      local dir, buf = setup_plan({
        "## Feature 1: Alpha",
        "[1-alpha.md](features/1-alpha.md)",
        "",
        "## Feature 2: Beta",
        "[2-beta.md](features/2-beta.md)",
      })
      write(dir .. "/features/1-alpha.md", { "## Feature 1: Alpha", "- [ ] 1.1 a" })
      write(dir .. "/features/2-beta.md", { "## Feature 2: Beta", "- [ ] 2.1 b" })
      move.move_feature_down(buf, 1)
      assert.same({
        "## Feature 1: Beta",
        "[1-beta.md](features/1-beta.md)",
        "",
        "## Feature 2: Alpha",
        "[2-alpha.md](features/2-alpha.md)",
      }, get_lines(buf))
      assert.same({ "## Feature 1: Beta", "- [ ] 1.1 b" }, read(dir .. "/features/1-beta.md"))
      assert.same({ "## Feature 2: Alpha", "- [ ] 2.1 a" }, read(dir .. "/features/2-alpha.md"))
      assert.is_false(exists(dir .. "/features/1-alpha.md"))
      assert.is_false(exists(dir .. "/features/2-beta.md"))
    end)

    it("renames following files when a feature is removed", function()
      local dir, buf = setup_plan({
        "## Feature 1: Alpha",
        "## Feature 2: Beta",
        "[2-beta.md](features/2-beta.md)",
      })
      write(dir .. "/features/2-beta.md", { "## Feature 2: Beta" })
      remove.remove_feature(buf, 1)
      assert.same({ "## Feature 1: Beta", "[1-beta.md](features/1-beta.md)" }, get_lines(buf))
      assert.is_true(exists(dir .. "/features/1-beta.md"))
    end)

    it("does not overwrite an unrelated existing target", function()
      local dir, buf = setup_plan({
        "## Feature 1: Beta",
        "[2-beta.md](features/2-beta.md)",
      })
      write(dir .. "/features/2-beta.md", { "two" })
      write(dir .. "/features/1-beta.md", { "squatter" })
      local notify = vim.notify
      vim.notify = function() end
      renumber.renumber(buf)
      vim.notify = notify
      assert.same({ "squatter" }, read(dir .. "/features/1-beta.md"))
      assert.same({ "two" }, read(dir .. "/features/2-beta.md"))
      assert.equals("[2-beta.md](features/2-beta.md)", get_lines(buf)[2])
    end)

    it("re-slugs a file when its feature header is renamed", function()
      local dir, buf = setup_plan({
        "## Feature 1: New Name",
        "[1-old-name.md](features/1-old-name.md)",
      })
      write(dir .. "/features/1-old-name.md", { "## Feature 1: Old Name", "- [ ] 1.1 a" })
      assert.equals(1, ff.sync(buf))
      assert.is_false(exists(dir .. "/features/1-old-name.md"))
      assert.same({ "## Feature 1: New Name", "- [ ] 1.1 a" }, read(dir .. "/features/1-new-name.md"))
      assert.equals("[1-new-name.md](features/1-new-name.md)", get_lines(buf)[2])
    end)

    it("is a no-op for unnamed buffers", function()
      local buf = vim.api.nvim_create_buf(false, true)
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
        "## Feature 1: Beta", "[2-beta.md](features/2-beta.md)",
      })
      assert.equals(0, ff.sync(buf))
      assert.equals("[2-beta.md](features/2-beta.md)", get_lines(buf)[2])
    end)
  end)

  describe("remove", function()
    it("deletes the referenced feature file", function()
      local dir, buf = setup_plan({
        "## Feature 1: Alpha",
        "[1-alpha.md](features/1-alpha.md)",
        "",
        "## Feature 2: Beta",
        "[2-beta.md](features/2-beta.md)",
      })
      write(dir .. "/features/1-alpha.md", { "## Feature 1: Alpha" })
      write(dir .. "/features/2-beta.md", { "## Feature 2: Beta" })
      assert.is_true(remove.remove_feature(buf, 1))
      assert.is_false(exists(dir .. "/features/1-alpha.md"))
      assert.is_true(exists(dir .. "/features/1-beta.md"))
      assert.same({ "## Feature 1: Beta", "[1-beta.md](features/1-beta.md)" }, get_lines(buf))
    end)

    it("aborts when the feature file has unsaved changes", function()
      local dir, buf = setup_plan({ "## Feature 1: Alpha", "[1-alpha.md](features/1-alpha.md)" })
      local path = dir .. "/features/1-alpha.md"
      write(path, { "## Feature 1: Alpha" })
      local fb = vim.fn.bufadd(path)
      vim.fn.bufload(fb)
      vim.api.nvim_buf_set_lines(fb, -1, -1, false, { "- [ ] 1.1 unsaved" })
      local notify = vim.notify
      vim.notify = function() end
      assert.is_false(remove.remove_feature(buf, 1))
      vim.notify = notify
      assert.is_true(exists(path))
      assert.equals(2, #get_lines(buf))
      vim.api.nvim_buf_delete(fb, { force = true })
    end)
  end)

  describe("kick", function()
    it("moves the feature file contents into the kicked file", function()
      local dir, buf = setup_plan({ "## Feature 1: Alpha", "[1-alpha.md](features/1-alpha.md)" })
      write(dir .. "/features/1-alpha.md", { "## Feature 1: Alpha", "", "- [ ] 1.1 a", "  - [x] 1.1.1 b" })
      local kicked = dir .. "/kicked.md"
      config.setup({ kicked = kicked })
      require("task-manager.kick").kick(buf, 1)
      assert.same({ "## Feature 1: Alpha", "- [ ] 1.1 a", "  - [x] 1.1.1 b" }, read(kicked))
      assert.is_false(exists(dir .. "/features/1-alpha.md"))
    end)
  end)

  describe("eject", function()
    it("inlines the feature file contents as plain text and deletes the file", function()
      local dir, buf = setup_plan({ "## Feature 1: Alpha", "[1-alpha.md](features/1-alpha.md)" })
      write(dir .. "/features/1-alpha.md", { "## Feature 1: Alpha", "- [ ] 1.1 a", "notes" })
      require("task-manager.eject").eject_feature(buf, 1)
      assert.same({ "Alpha", "a", "notes" }, get_lines(buf))
      assert.is_false(exists(dir .. "/features/1-alpha.md"))
    end)
  end)

  describe("to_file", function()
    it("moves an inline feature body into a feature file", function()
      local dir, buf = setup_plan({
        "## Feature 1: Alpha",
        "- [ ] 1.1 a",
        "  - [ ] 1.1.1 b",
        "",
        "---",
        "## Feature 2: Beta",
      })
      local path = ff.to_file(buf, 2)
      assert.equals(dir .. "/features/1-alpha.md", path)
      assert.same({ "## Feature 1: Alpha", "- [ ] 1.1 a", "  - [ ] 1.1.1 b" }, read(path))
      assert.same({
        "## Feature 1: Alpha",
        "[1-alpha.md](features/1-alpha.md)",
        "",
        "---",
        "## Feature 2: Beta",
      }, get_lines(buf))
    end)

    it("refuses a feature that already has a file", function()
      local _, buf = setup_plan({ "## Feature 1: Alpha", "[1-alpha.md](features/1-alpha.md)" })
      local notify = vim.notify
      vim.notify = function() end
      assert.is_nil(ff.to_file(buf, 1))
      vim.notify = notify
    end)

    it("change_to_feature_file turns a plain line into a header-only feature file", function()
      local dir, buf = setup_plan({ "## Feature 1: Alpha", "- [ ] 1.1 a", "", "Beta" })
      local path = ff.change_to_feature_file(buf, 4)
      assert.equals(dir .. "/features/2-beta.md", path)
      assert.same({ "## Feature 2: Beta", "" }, read(path))
      assert.same({
        "## Feature 1: Alpha", "- [ ] 1.1 a", "",
        "## Feature 2: Beta", "[2-beta.md](features/2-beta.md)",
      }, get_lines(buf))
    end)
  end)

  describe("add_to_file", function()
    it("redirect_path resolves the file of a file-backed feature only", function()
      local dir, buf = setup_plan({
        "## Feature 1: Alpha",
        "[1-alpha.md](features/1-alpha.md)",
        "## Feature 2: Beta",
        "- [ ] 2.1 b",
      })
      assert.equals(dir .. "/features/1-alpha.md", ff.redirect_path(buf, 2))
      assert.is_nil(ff.redirect_path(buf, 3))
      assert.is_nil(ff.redirect_path(buf, 4))
    end)

    it("appends tasks and subtasks to the feature file", function()
      local dir = setup_plan()
      local path = dir .. "/features/1-alpha.md"
      write(path, { "## Feature 1: Alpha", "- [ ] 1.1 a", "" })
      assert.equals(3, ff.add_to_file(path, "task", "b"))
      vim.bo.shiftwidth = 2
      assert.equals(4, ff.add_to_file(path, "subtask", "c"))
      assert.same({
        "## Feature 1: Alpha", "- [ ] 1.1 a", "- [ ] 1.2 b", "  - [ ] 1.2.1 c", "",
      }, get_lines(0))
      vim.api.nvim_buf_delete(0, { force = true })
    end)
  end)

  describe("aggregation", function()
    local function plan()
      local dir, buf = setup_plan({
        "## Feature 1: Alpha",
        "[1-alpha.md](features/1-alpha.md)",
        "",
        "## Feature 2: Beta",
        "- [x] 2.1 inline",
      })
      write(dir .. "/features/1-alpha.md", {
        "## Feature 1: Alpha", "- [x] 1.1 done", "- [ ] 1.2 todo", "  - [ ] 1.2.1 sub",
      })
      return dir, buf
    end

    it("splices feature file tasks in at their link line", function()
      local dir, buf = plan()
      local got = {}
      for _, en in ipairs(ff.aggregate(buf)) do
        got[#got + 1] = (en.path and "F" or "S") .. ":" .. en.lnum
      end
      assert.same({ "S:1", "F:2", "F:3", "F:4", "S:4", "S:5" }, got)
      assert.is_truthy(dir)
    end)

    it("statusline counts tasks in feature files", function()
      local _, buf = plan()
      assert.equals("%#TaskStatuslineIcon#󰄲%* 2/3", require("task-manager.statusline").summary(buf))
    end)

    it("goto_target opens the feature file", function()
      local dir, buf = plan()
      vim.api.nvim_set_current_buf(buf)
      assert.is_true(require("task-manager.navigate").goto_target(buf, "1.2.1"))
      assert.equals(dir .. "/features/1-alpha.md", vim.api.nvim_buf_get_name(0))
      assert.equals(4, vim.api.nvim_win_get_cursor(0)[1])
      vim.api.nvim_buf_delete(0, { force = true })
    end)

    it("next incomplete descends into the feature file from the link line", function()
      local dir, buf = plan()
      vim.api.nvim_set_current_buf(buf)
      assert.is_true(require("task-manager.navigate").goto_next_incomplete(buf, 2, false))
      assert.equals(dir .. "/features/1-alpha.md", vim.api.nvim_buf_get_name(0))
      assert.equals(3, vim.api.nvim_win_get_cursor(0)[1])
      vim.api.nvim_buf_delete(0, { force = true })
    end)

    it("prev complete from a later spec line lands in the feature file", function()
      local dir, buf = plan()
      vim.api.nvim_set_current_buf(buf)
      assert.is_true(require("task-manager.navigate").goto_prev_complete(buf, 4, false))
      assert.equals(dir .. "/features/1-alpha.md", vim.api.nvim_buf_get_name(0))
      assert.equals(2, vim.api.nvim_win_get_cursor(0)[1])
      vim.api.nvim_buf_delete(0, { force = true })
    end)

    it("show remaining lists feature file tasks under their feature", function()
      local _, buf = plan()
      local sr = require("task-manager.show_remaining")
      vim.api.nvim_set_current_buf(buf)
      sr.show_remaining(buf)
      assert.same({ "## Feature 1: Alpha", "- [ ] 1.2 todo", "  - [ ] 1.2.1 sub" }, get_lines(0))
      sr.show_all(buf)
    end)
  end)
end)
