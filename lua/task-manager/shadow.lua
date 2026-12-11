local ff = require("task-manager.feature_file")

local M = {}

local ns = vim.api.nvim_create_namespace("task-manager_shadow")

---Recompute and redraw all shadow virtual text for `bufnr`.
---@param bufnr integer
function M.refresh(bufnr)
	vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)

	local entries = ff.aggregate(bufnr)

	-- Count total and complete tasks per feature number (including tasks in
	-- referenced feature files)
	local totals = {}
	local complete = {}
	for _, en in ipairs(entries) do
		local token = en.token
		if token.type == "task" then
			local fn = token.fn
			totals[fn] = (totals[fn] or 0) + 1
			if en.line:find("%[x%]") then
				complete[fn] = (complete[fn] or 0) + 1
			end
		end
	end

	-- Place virtual text on each feature line
	for _, en in ipairs(entries) do
		local token = en.token
		if token.type == "feature" and not en.path then
			local fn = token.fn
			local total = totals[fn] or 0
			local done = complete[fn] or 0
			vim.api.nvim_buf_set_extmark(bufnr, ns, token.lnum - 1, 0, {
				virt_text = { { string.format(" %d/%d tasks complete", done, total), "Comment" } },
				virt_text_pos = "eol",
			})
		end
	end
end

---Attach shadow refresh to a buffer via autocmd.
---@param bufnr integer
function M.attach(bufnr)
	local group = vim.api.nvim_create_augroup("task-manager_shadow_" .. bufnr, { clear = true })
	vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
		buffer = bufnr,
		group = group,
		callback = function()
			M.refresh(bufnr)
		end,
	})
	M.refresh(bufnr)
end

return M
