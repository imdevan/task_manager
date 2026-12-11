# task-manager.nvim

A Neovim plugin for managing structured plan/task markdown files.

## Installation

### lazy.nvim

```lua
{
  "imdevan/task-manager.nvim",
  opts = {},
}
```

## Running tests

Requires [plenary.nvim](https://github.com/nvim-lua/plenary.nvim) on your runtime path (or a clone in `vendor/plenary.nvim`).

```bash
nvim --headless -c "PlenaryBustedDirectory tests/ {minimal_init = 'tests/minimal_init.lua'}"

# or 

just test
```

### Configuration

```lua
{
  "imdevan/task-manager.nvim",
  opts = {
    tokens = {
      feature = "## Feature",
      task    = "- [ ]",
      subtask = "- [ ]",
    },
    keymaps = {
      enabled = true,
    },
    spacing = {
      after_feature  = 0,
      after_task     = 0,
      after_subtask  = 0,
      before_feature = 0,
      before_task    = 0,
      before_subtask = 0,
    },
    shadow = {
      auto_attach = true,
    },
    feature_line = false,
    zero_index   = false,
    kicked       = "kicked",
    spec          = "plan/tasks.md",
    feature_files = true,
    features_dir  = "features",
  },
}
```

### `feature_line`

When `true`, a `---` separator is inserted between features on add and sort. Defaults to `false`.

```
## Feature 1: Auth

---
## Feature 2: Dashboard
```

### `zero_index`

When `true`, feature, task, and subtask numbering starts at `0` instead of `1`. Defaults to `false`.

```
## Feature 0: Setup
- [ ] 0.0 Install dependencies
  - [ ] 0.0.0 Add to package.json
```

### `kicked`

File name (relative to the project root) for items moved by the kick command. If no `.md` extension is provided, `.md` is assumed. Defaults to `"kicked"` (i.e., `kicked.md`).

### `spec`

Path to the PRD (product requirements document) file or directory, relative to the project root. Can point to a specific file or a directory. Defaults to `"plan/tasks.md"`.

### `feature_files` / `features_dir`

When `feature_files` is `true` (default), `TaskAddFeature` stores each new feature in its own file at
`<spec dir>/<features_dir>/<N>-<slug>.md` (e.g. `plan/features/3-add-feature-file.md`) and adds a
reference line beneath the feature header in the spec:

```
## Feature 3: Add feature file
[3-add-feature-file.md](features/3-add-feature-file.md)
```

Whenever features are renumbered (add, remove, move, sort, renumber), the referenced files are renamed
to match and the feature numbers inside them are rewritten. Files with unsaved changes in an open
buffer, or whose new name is already taken, are skipped with a warning. Renaming a feature header
re-slugs its file (and the header inside it) the next time the spec is saved, or on
`TaskSyncFeatureFiles`. Set `feature_files = false` to make `TaskAddFeature` behave like
`TaskAddInlineFeature` (and to disable the sync-on-save autocmd).

Other commands understand file-backed features:

- `TaskAddFeature` run from inside a feature file adds the new feature to the spec file (right after
  the current feature) rather than to the feature file.
- `TaskAddTask` / `TaskAddSubtask` with the cursor on a file-backed feature's header or link line
  open its feature file and append the task / subtask there.
- `TaskRemoveFeature` deletes the feature file (aborts if the file has unsaved changes).
- `TaskKick` on a file-backed feature writes the file's contents to the kicked file and deletes it.
- `TaskEjectFeature` inlines the file's contents (as plain text) in place of the link and deletes it.
- `TaskFeatureToFile` moves an existing inline feature into its own feature file;
  `TaskChangeToFeatureFile` / `TaskAddOrChange feature_file` change a line into a file-backed feature.
- `TaskGoto`, next/prev (in)complete, `TaskShowRemaining`, the statusline and shadow counts include the
  tasks inside referenced feature files; jumping to one opens its file.

## Keymaps

All keymaps are prefixed with `<leader>t`. Set `keymaps.enabled = false` to disable.

| Key | Action |
|-----|--------|
| `<leader>tt` | Toggle checkbox |
| `<leader>taf` | Add feature (own file) |
| `<leader>taF` | Add feature (inline) |
| `<leader>tat` | Add task |
| `<leader>tas` | Add subtask |
| `<leader>trf` | Remove feature |
| `<leader>trt` | Remove task |
| `<leader>trs` | Remove subtask |
| `<leader>tmK` | Move feature up |
| `<leader>tmJ` | Move feature down |
| `<leader>tmk` | Move task up |
| `<leader>tmj` | Move task down |
| `<leader>t[` | Move subtask up |
| `<leader>t]` | Move subtask down |
| `<leader>tmg` | Move FTS item to target number (e.g. `3`, `2.1`) |
| `<leader>tee` | Eject (feature, task, or subtask under cursor) |
| `<leader>tef` | Eject feature |
| `<leader>tet` | Eject task |
| `<leader>tes` | Eject subtask |
| `<leader>tg` | Go to target (e.g. `3`, `3.2`, `3.2.1`) |
| `<leader>tn` | Next incomplete |
| `<leader>tp` | Prev incomplete |
| `<leader>tN` | Next complete |
| `<leader>tP` | Prev complete |
| `<leader>tS` | Sort document |
| `<leader>tcf` | Change current line to feature |
| `<leader>tct` | Change current line to task |
| `<leader>tcs` | Change current line to subtask |
| `<leader>tcF` | Change current line to feature (own file) |
| `<leader>tF` | Move inline feature into its own file |
| `<leader>ts` | Show remaining (incomplete) tasks |
| `<leader>tk` | Kick (move) FTS item to kicked file |
| `<leader>tR` | Renumber FTS tokens in place |
| `<C-t>` | Open spec file |
| `<M-S-b>` | Add feature in its own file (normal/insert) |
| `<C-M-S-b>` | Add or change to inline feature (normal/insert) |
| `<M-S-n>` | Add or change to task (normal/insert) |
| `<M-S-m>` | Add or change to subtask (normal/insert) |

## Commands

| Command | Description |
|---------|-------------|
| `TaskToggleCheckbox` | Toggle task/subtask checkbox on the current line |
| `TaskAddFeature` | Prompt for a name, add the feature with a reference line, create `<features_dir>/<N>-<slug>.md` and open it |
| `TaskAddInlineFeature` | Prompt for a name and insert a new inline feature at the cursor line |
| `TaskAddTask` | Prompt for a name and insert a new task under the feature at the cursor |
| `TaskAddSubtask` | Prompt for a name and insert a new subtask under the task at the cursor |
| `TaskRemoveFeature` | Remove the feature under the cursor and all its tasks/subtasks |
| `TaskRemoveTask` | Remove the task under the cursor and all its subtasks |
| `TaskRemoveSubtask` | Remove the subtask under the cursor |
| `TaskMoveFeatureUp` | Move the feature under the cursor up |
| `TaskMoveFeatureDown` | Move the feature under the cursor down |
| `TaskMoveTaskUp` | Move the task under the cursor up within its feature |
| `TaskMoveTaskDown` | Move the task under the cursor down within its feature |
| `TaskMoveSubtaskUp` | Move the subtask under the cursor up within its task |
| `TaskMoveSubtaskDown` | Move the subtask under the cursor down within its task |
| `TaskMoveTo` | Move FTS item under the cursor to a target feature/task/subtask number |
| `TaskEject` | Eject the feature, task, or subtask under the cursor (strip tokens, leaving plain text) |
| `TaskEjectFeature` | Eject the feature under the cursor (strip tokens, leaving plain text) |
| `TaskEjectTask` | Eject the task under the cursor (strip tokens, leaving plain text) |
| `TaskEjectSubtask` | Eject the subtask under the cursor (strip token, leaving plain text) |
| `TaskGoto` | Go to a specific feature, task, or subtask by number (e.g., `3`, `3.2`, `3.2.1`) |
| `TaskNextIncomplete` | Go to the next incomplete (unchecked) task or subtask |
| `TaskPrevIncomplete` | Go to the previous incomplete (unchecked) task or subtask |
| `TaskNextComplete` | Go to the next complete (checked) task or subtask |
| `TaskPrevComplete` | Go to the previous complete (checked) task or subtask |
| `TaskSort` | Sort the entire document by numbers |
| `TaskChangeToFeature` | Change the current line into a feature token |
| `TaskChangeToTask` | Change the current line into a task token (converts a feature to a task of the preceding feature if needed) |
| `TaskChangeToSubtask` | Change the current line into a subtask token |
| `TaskChangeToFeatureFile` | Change the current line into a feature backed by its own file (converts an inline feature) |
| `TaskFeatureToFile` | Move the inline feature under the cursor into `<features_dir>/<N>-<slug>.md` |
| `TaskSyncFeatureFiles` | Rename feature files to match current feature numbers and header names |
| `TaskAddOrChange [feature\|task\|subtask\|feature_file]` | On a blank line, add a new feature/task/subtask; otherwise change the current line into one (prompts for the kind if omitted) |
| `TaskShadowAttach` | Attach shadow virtual text (completion counts) to the current buffer |
| `TaskShowRemaining` | Show only remaining (incomplete) tasks in a scratch buffer — press `<cr>`/`i`/`e` to jump to a task, `q` to return |
| `TaskKick` | Move the FTS item under the cursor to the kicked file (copies it with its parent feature context, then removes it from the current buffer) |
| `TaskRenumber` | Renumber all FTS tokens in the current buffer in place (auto-detects 0-based vs 1-based from existing numbers) |
| `TaskOpenSpec` | Open the spec file (config.spec) from anywhere in the project |

## Custom Keymaps

Set `keymaps.enabled = false` and define your own mappings using the commands directly:

```lua
{
  "imdevan/template.nvim",
  opts = { keymaps = { enabled = false } },
  config = function(_, opts)
    require("template").setup(opts)
    vim.keymap.set("n", "<leader>tt", "<cmd>TaskToggleCheckbox<cr>")
    vim.keymap.set("n", "<leader>taf", "<cmd>TaskAddFeature<cr>")
    -- etc.
  end,
}
```

## Lualine

`require("template.statusline").summary()` returns a formatted string like `󰄲 6/7` for the current buffer (empty string when no tasks exist).

```lua
require("lualine").setup({
  sections = {
    lualine_x = {
      { require("template.statusline").summary },
    },
  },
})
```
