-- Optional browser providers share the comparison already selected in Neovim.
local M = { running = {}, checks = {} }

local function key(root, revisions) return vim.json.encode({ root, revisions }) end
function M.invalidate() M.checks = {} end

function M.provider()
  local selected = vim.env.TESSERA_NVIM_REVIEW
  if not selected or selected == '' then
    local path = vim.fs.joinpath(vim.fs.dirname(vim.fn.stdpath('config')), 'tessera', 'nvim-review')
    if vim.fn.filereadable(path) == 1 then selected = vim.fn.readfile(path)[1] or '' end
  end
  selected = selected or 'none'
  if selected == 'none' or selected == 'plannotator' then return selected end
  return 'none' -- An invalid setting must not silently select a different provider.
end

function M.label() return 'Plannotator' end

function M.available(root, revisions, onchange)
  if M.provider() ~= 'plannotator' or vim.fn.executable('pln') ~= 1 then return false end
  local id = key(root, revisions)
  local entry = M.checks[id]
  if not entry then entry = {}; M.checks[id] = entry end
  entry.onchange = onchange
  if not entry.pending and (not entry.time or vim.uv.now() - entry.time > 1000) then
    entry.pending = true
    local cmd = { 'git', '-C', root, 'diff', '--quiet', '--no-ext-diff', '--no-textconv' }
    if revisions[1] == 'staged' then cmd[#cmd + 1] = '--cached'
    elseif revisions[1] ~= 'working' then
      cmd[#cmd + 1] = revisions[2] or revisions[1] .. '^'
      cmd[#cmd + 1] = revisions[1]
    end
    cmd[#cmd + 1] = '--'
    local ok = pcall(vim.system, cmd, { text = true, timeout = 5000 }, vim.schedule_wrap(function(result)
      if M.checks[id] ~= entry then return end
      local previous = entry.changed
      entry.changed, entry.time, entry.pending = result.code == 1, vim.uv.now(), false
      if previous ~= entry.changed and entry.onchange then entry.onchange() end
    end))
    if not ok then entry.pending, entry.changed, entry.time = false, false, vim.uv.now() end
  end
  return entry.changed == true
end

function M.show_result()
  if M.result and vim.api.nvim_buf_is_valid(M.result) then
    vim.cmd('botright split')
    vim.api.nvim_win_set_buf(0, M.result)
  else vim.notify('No Plannotator result yet') end
end

function M.open(root, revisions, feedback)
  local provider = M.provider()
  if provider == 'none' then feedback('Browser review is disabled'); return end
  if vim.fn.executable('pln') ~= 1 then feedback('Install Tessera Review to provide pln'); return end
  local key = vim.json.encode({ root, revisions })
  if M.running[key] then feedback('This Plannotator review is already open'); return end
  -- Reserve before the asynchronous capture so repeated clicks cannot race.
  M.running[key] = true
  local cmd = { 'git', '-C', root, 'diff', '--binary', '--no-ext-diff', '--no-textconv', '--no-color' }
  if revisions[1] == 'staged' then cmd[#cmd + 1] = '--cached'
  elseif revisions[1] ~= 'working' then
    cmd[#cmd + 1] = revisions[2] or revisions[1] .. '^'
    cmd[#cmd + 1] = revisions[1]
  end
  cmd[#cmd + 1] = '--'
  local capturing, capture_error = pcall(vim.system, cmd, { text = true, timeout = 15000 }, vim.schedule_wrap(function(capture)
    if capture.code ~= 0 then
      M.running[key] = nil; feedback('Cannot capture comparison: ' .. vim.trim(capture.stderr or '')); return
    end
    if capture.stdout == '' then M.running[key] = nil; feedback('No changes to show in Plannotator'); return end
    feedback('Plannotator view only: feedback returns to Neovim; no agent is assigned')
    local comparison = table.concat(revisions, ' vs ')
    local ok, process = pcall(vim.system, { 'pln', 'review', '--patch-file', '-', '--title',
      vim.fn.fnamemodify(root, ':t') .. ' · ' .. comparison },
      { cwd = root, text = true, stdin = capture.stdout }, vim.schedule_wrap(function(result)
        M.running[key] = nil
        local text = (result.stdout or '') .. (result.stderr or '')
        if not M.result or not vim.api.nvim_buf_is_valid(M.result) then
          M.result = vim.api.nvim_create_buf(false, true)
          vim.bo[M.result].bufhidden = 'hide'
          vim.bo[M.result].buftype = 'nofile'
          vim.api.nvim_buf_set_name(M.result, 'tessera-review-result')
        end
        vim.bo[M.result].modifiable = true
        vim.api.nvim_buf_set_lines(M.result, 0, -1, false, vim.split(text, '\n', { plain = true }))
        vim.bo[M.result].modifiable = false
        feedback(('Plannotator exited %d; :BrowserReviewResult shows its output'):format(result.code))
      end))
    if not ok then M.running[key] = nil; feedback('Cannot start Plannotator: ' .. tostring(process)); return end
    M.running[key] = process
  end))
  if not capturing then M.running[key] = nil; feedback('Cannot capture comparison: ' .. tostring(capture_error)) end
end

vim.api.nvim_create_user_command('BrowserReviewResult', M.show_result, {})
vim.api.nvim_create_user_command('ReviewInbox', function(args)
  local command = { 'pln', 'inbox', '--open' }
  if args.args ~= '' then command[#command + 1] = args.args end
  local ok, err = pcall(vim.system, command, { text = true }, vim.schedule_wrap(function(result)
    if result.code ~= 0 then vim.notify('Cannot open Inbox: ' .. vim.trim(result.stderr or ''), vim.log.levels.ERROR) end
  end))
  if not ok then vim.notify(tostring(err), vim.log.levels.ERROR) end
end, { nargs = '?' })

return M
