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

function M.label() return 'Review' end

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
      local function finish(changed)
        if M.checks[id] ~= entry then return end
        local previous = entry.changed
        entry.changed, entry.time, entry.pending = changed, vim.uv.now(), false
        if previous ~= changed and entry.onchange then entry.onchange() end
      end
      if result.code == 0 and revisions[1] == 'working' then
        local started = pcall(vim.system, { 'git', '-C', root, 'ls-files', '--others', '--exclude-standard' },
          { text = true, timeout = 5000 }, vim.schedule_wrap(function(files)
            finish(files.code == 0 and files.stdout ~= '')
          end))
        if not started then finish(false) end
      else finish(result.code == 1) end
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
    -- Native Git modes keep Plannotator's own live-thread context. Arbitrary
    -- historical ranges remain exact static inspections, never a different diff.
    local function start(native, inbox)
      if native then
        feedback(inbox and 'Threads > Send delivers to your chosen connected agent; final Send Feedback returns here'
          or 'Local review: agent delivery is not confirmed. Start Inbox and connect the agent; final feedback stays in Neovim')
      else
        feedback('History snapshot only: agent sending is unavailable for this comparison; feedback returns to Neovim')
      end
      local comparison = table.concat(revisions, ' vs ')
      local command = { 'pln', 'review', '--title', vim.fn.fnamemodify(root, ':t') .. ' · ' .. comparison }
      if native then
        vim.list_extend(command, { '--git', '--no-git-remote-check' })
        vim.list_extend(command, native)
      else vim.list_extend(command, { '--patch-file', '-' }) end
      local ok, process = pcall(vim.system, command,
        { cwd = root, text = true, stdin = not native and capture.stdout or nil }, vim.schedule_wrap(function(result)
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
    end
    local function launch(native)
      if not native then start(nil); return end
      -- Read-only readiness check: never start Inbox or register an agent here.
      local started = pcall(vim.system, { 'pln', 'inbox', 'status', '--json' },
        { text = true, timeout = 5000 }, vim.schedule_wrap(function(status)
          local decoded, state = pcall(vim.json.decode, status.stdout or '')
          start(native, status.code == 0 and decoded and type(state) == 'table' and state.running == true)
        end))
      if not started then start(native, false) end
    end
    local function select_mode()
      if revisions[1] == 'working' then launch({ '--diff-type', 'unstaged' })
      elseif revisions[1] == 'staged' then launch({ '--diff-type', 'staged' })
      else
        local started, err = pcall(vim.system, { 'git', '-C', root, 'rev-parse', '--revs-only', '--end-of-options', 'HEAD', revisions[1] .. '^{commit}' },
          { text = true, timeout = 5000 }, vim.schedule_wrap(function(resolved)
            local refs = vim.split(vim.trim(resolved.stdout or ''), '\n', { plain = true })
            if resolved.code == 0 and #refs == 2 and refs[1] == refs[2] then
              launch(revisions[2] and { '--diff-type', 'branch', '--base', revisions[2] } or { '--diff-type', 'last-commit' })
            else launch(nil) end
          end))
        if not started then M.running[key] = nil; feedback('Cannot resolve comparison: ' .. tostring(err)) end
      end
    end
    if capture.stdout ~= '' then select_mode()
    elseif revisions[1] == 'working' then
      local started, err = pcall(vim.system, { 'git', '-C', root, 'ls-files', '--others', '--exclude-standard' },
        { text = true, timeout = 5000 }, vim.schedule_wrap(function(files)
          if files.code == 0 and files.stdout ~= '' then select_mode()
          else M.running[key] = nil; feedback('No changes to show in Plannotator') end
        end))
      if not started then M.running[key] = nil; feedback('Cannot list changes: ' .. tostring(err)) end
    else M.running[key] = nil; feedback('No changes to show in Plannotator') end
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
