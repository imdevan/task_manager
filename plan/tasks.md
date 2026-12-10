

## Feature 1: add AddOrChange command
- [x] 1.1 wrapper around add or change
  - [x] 1.1.1 if line is empty add command with sub commands to add a feature, task, or sub task
  - [x] 1.1.2 if there is already text or another fts on the line, execute the change command
  - [x] 1.1.3 `TaskAddOrChange [feature|task|subtask]` command with completion; prompts for kind when omitted
  - [x] 1.1.4 tests in `tests/add_or_change_spec.lua`

- [x] 1.2 add additional default keybinds for task manager
- change line or create new
ctrl+shift+: (no leader; normal, or insert mode mode)
  - [x] 1.2.1 b - feature (`<C-S-b>`)
  - [x] 1.2.2 n - task (`<C-S-n>`)
  - [x] 1.2.3 m - subask (`<C-S-m>`)
  - [x] 1.2.4 document keymaps and command in README

## Feature 2: fix change subtask to task
- [x] 2.1 when a subtask is changed to a task the remaining sub tasks should reset their numbering
  - [x] 2.1.1 promoted task is outdented to its parent task's indent level
  - [x] 2.1.2 following sibling subtasks become children of the new task, renumbered from 1
  - [x] 2.1.3 tests in `tests/change_spec.lua`

Consider:
```
- [ ] 5.2 foo
  - [ ] 5.2.1 foo
  - [ ] 5.2.2 foo
  - [ ] 5.2.3 foo
  - [ ] 5.2.4 foo
```

i hit alt+shift+n: 
```
- [ ] 5.2 foo
  - [ ] 5.2.1 foo
  - [ ] 5.2.2 foo
  - [ ] 5.3 foo
  - [ ] 5.3.4 foo
```

should be:
```
- [ ] 5.2 foo
  - [ ] 5.2.1 foo
  - [ ] 5.2.2 foo
- [ ] 5.3 foo
  - [ ] 5.3.1 foo
```

## Feature 3: Add feature file


refactor: features are now saved in seperate files by default 

move = currently TaskAddFeature implementation to TaskAddInlineFeature

New TaskAddFeature:
add feature file in plan/features/
should create file in plan/features/#-feature-name.md
with a reference in tasks.md
replace M-B default command with this one. 
move what is currently M-B command default keybind to C-M-B 
refactor other taskmanager commands to use this new paradigm. 

moving a feature may now change the name of files and propagate through the features folder etc.

- [x] 3.1 move current TaskAddFeature implementation to TaskAddInlineFeature
- [x] 3.2 new TaskAddFeature creates a feature file
  - [x] 3.2.1 creates `plan/features/<N>-<slug>.md` (dir relative to spec file, configurable via `features_dir`)
  - [x] 3.2.2 inserts feature header + `[N-slug.md](features/N-slug.md)` reference line in tasks.md
  - [x] 3.2.3 opens the new feature file after creating it
  - [x] 3.2.4 `feature_files = false` makes TaskAddFeature fall back to inline
- [x] 3.3 keymaps
  - [x] 3.3.1 `<M-S-b>` → TaskAddFeature (file)
  - [x] 3.3.2 old `<M-S-b>` (TaskAddOrChange feature) moved to `<C-M-S-b>`
  - [x] 3.3.3 `<leader>taF` → TaskAddInlineFeature
- [x] 3.4 propagate renumbering to feature files
  - [x] 3.4.1 renumber / push_down / push_up sync file names when feature numbers change (covers add, remove, move, sort, renumber)
  - [x] 3.4.2 two-phase rename so swapped features don't collide
  - [x] 3.4.3 rewrite feature/task/subtask numbers inside renamed files
  - [x] 3.4.4 skip with warning if target exists or file buffer has unsaved changes
  - [x] 3.4.5 tests in `tests/feature_file_spec.lua`
  - [x] 3.4.6 document in README
- [x] 3.5 fix: when adding a feature from another feature file the new feature should be created inthe same directory (do not nest plan/features/features)
  - [x] 3.5.1 `add_feature` detects when the buffer lives in `<plan>/<features_dir>/` and uses the plan dir as base (also works for nested `features_dir` like `docs/features`)
  - [x] 3.5.2 link line inserted into the feature file is relative to it (`[N-slug.md](N-slug.md)`)
  - [x] 3.5.3 tests in `tests/feature_file_spec.lua`
- [ ] 3.6 refactor remaining commands to the feature-file paradigm
  - [ ] 3.6.1 TaskRemoveFeature deletes (or archives) the referenced feature file (currently left orphaned)
  - [ ] 3.6.2 TaskKick of a file-backed feature moves/copies its file contents to kicked
  - [ ] 3.6.3 TaskEjectFeature on a file-backed feature: decide whether to inline file contents
  - [ ] 3.6.4 TaskChangeToFeature / AddOrChange feature optionally create a feature file
  - [ ] 3.6.5 TaskAddTask / TaskAddSubtask from tasks.md add into the referenced feature file
  - [ ] 3.6.6 renaming a feature header re-slugs its file name (currently only the number is synced)
  - [ ] 3.6.7 navigation / show remaining / statusline aggregate tasks across feature files
  - [ ] 3.6.8 TaskAddFeature invoked from inside a feature file targets the spec file
  - [ ] 3.6.9 command to convert an existing inline feature into a feature file
