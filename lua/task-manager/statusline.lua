local ff = require("task-manager.feature_file")

local M = {}

vim.api.nvim_set_hl(0, "TaskStatuslineIcon", { ctermfg = 10, fg = "LightGreen", default = true })

---Return a statusline-friendly completion summary for `bufnr` (defaults to current buffer).
---Example: "Tasks: 3/7"
---Tasks inside referenced feature files are included.
---Returns "" when the buffer has no fts tasks.
---@param bufnr? integer
---@return string
function M.summary(bufnr)
	bufnr = bufnr or vim.api.nvim_get_current_buf()
	local done, total = 0, 0
	for _, en in ipairs(ff.aggregate(bufnr)) do
		if en.token.type == "task" then
			total = total + 1
			if en.line:find("%[x%]") then
				done = done + 1
			end
		end
	end
	if total == 0 then return "" end
	return string.format("%%#TaskStatuslineIcon#󰄲%%* %d/%d", done, total)
end

return M
