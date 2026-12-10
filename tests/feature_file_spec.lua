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

    it("creates the file alongside when invoked from a feature file", function()
      local dir = vim.fn.tempname()
      vim.fn.mkdir(dir .. "/features", "p")
      write(dir .. "/features/1-alpha.md", { "## Feature 1: Alpha" })
      local buf = vim.api.nvim_create_buf(false, false)
      vim.api.nvim_buf_set_name(buf, dir .. "/features/1-alpha.md")
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "## Feature 1: Alpha", "- [ ] 1.1 a" })
      local lnum, path = ff.add_feature(buf, 1, "Beta")
      assert.equals(dir .. "/features/2-beta.md", path)
      assert.is_true(exists(path))
      assert.is_false(exists(dir .. "/features/features"))
      assert.equals("[2-beta.md](2-beta.md)", get_lines(buf)[lnum + 1])
    end)

    it("handles a nested features_dir setting", function()
      config.setup({ features_dir = "docs/features" })
      local dir = vim.fn.tempname()
      vim.fn.mkdir(dir .. "/docs/features", "p")
      local buf = vim.api.nvim_create_buf(false, false)
      vim.api.nvim_buf_set_name(buf, dir .. "/docs/features/1-alpha.md")
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "## Feature 1: Alpha" })
      local _, path = ff.add_feature(buf, 1, "Beta")
      assert.equals(dir .. "/docs/features/2-beta.md", path)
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

    it("is a no-op for unnamed buffers", function()
      local buf = vim.api.nvim_create_buf(false, true)
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
        "## Feature 1: Beta", "[2-beta.md](features/2-beta.md)",
      })
      assert.equals(0, ff.sync(buf))
      assert.equals("[2-beta.md](features/2-beta.md)", get_lines(buf)[2])
    end)
  end)
end)
