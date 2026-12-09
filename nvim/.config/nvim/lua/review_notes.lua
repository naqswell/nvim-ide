-- Editor notes: local drafts with immutable source context and explicit send.
local M = { state = { count = 0, pending = 0, at = 0 } }
local api = vim.api

local function ui() return require('layout_ui') end
local function feedback(text) require('agent_ui').feedback(text) end

local function json_decode(text)
  local ok, value = pcall(vim.json.decode, text or '')
  return ok and type(value) == 'table' and value or nil
end

local function nilable(value) return value ~= vim.NIL and value or nil end

local function normalize(data)
  data.recipient = nilable(data.recipient)
  if data.drafts == vim.NIL then data.drafts = {} end
  if data.pending == vim.NIL then data.pending = {} end
  for _, draft in ipairs(data.drafts or {}) do
    for _, key in ipairs({ 'batch', 'receipt', 'sent_at' }) do
      if draft[key] == vim.NIL then draft[key] = nil end
    end
    if draft.selected == vim.NIL then draft.selected = false end
    if draft.changed == vim.NIL then draft.changed = false end
    if draft.unavailable == vim.NIL then draft.unavailable = false end
  end
  return data
end

local function run(args, root, input, callback)
  local ok, error = pcall(vim.system, args, {
    cwd = root, text = true, stdin = input, timeout = 20000,
  }, vim.schedule_wrap(function(result)
    callback(result.code, json_decode(result.stdout), result.stdout or '', result.stderr or '')
  end))
  if not ok then callback(1, nil, '', tostring(error)) end
end

function M.available()
  return vim.fn.executable('pln') == 1
end

function M.worktree()
  local last_turn = require('last_turn')
  if last_turn.is_current() and last_turn.worktree() then return last_turn.worktree() end
  local ok, diffview = pcall(require, 'diffview.lib')
  if ok then
    local current = diffview.get_current_view()
    if current and current.adapter and current.adapter.ctx then return current.adapter.ctx.toplevel end
  end
  local state = ui().active() and ui().state()
  if state and state.review and state.review.root then return state.review.root end
  return require('agent_ui').project_root()
end

function M.label()
  local count = M.state.count or 0
  if (M.state.pending_batches or 0) > 0 then return ('Notes %d!'):format(count) end
  if (M.state.changed or 0) > 0 and count > 0 then return ('Notes %d*'):format(count) end
  return count > 0 and ('Notes ' .. count) or 'Notes'
end

function M.invalidate()
  M.state.at = 0
  M.force = true
  M.dirty = true
  vim.schedule(function() M.refresh() end)
end

function M.refresh(done)
  if M.form then
    if done then done(M.state) end
    return
  end
  if not M.available() or M.state.pending then
    if done then done(M.state) end
    return
  end
  local force = M.force or M.dirty
  M.force, M.dirty = nil, nil
  if vim.uv.now() - (M.state.at or 0) < 4000 and not force then
    if done then done(M.state) end
    return
  end
  local root = M.worktree()
  M.state.pending = true
  run({ 'pln', 'note', 'list', '--json' }, root, nil, function(code, value)
    M.state.pending = false
    M.state.at = vim.uv.now()
    M.force = nil
    if code == 0 and value then
      value = normalize(value)
      M.state.count = #(value.drafts or {})
      M.state.pending_batches = #(value.pending or {})
      M.state.recipient = value.recipient
      M.state.changed = 0
      for _, draft in ipairs(value.drafts or {}) do
        if draft.unavailable or draft.changed then M.state.changed = M.state.changed + 1 end
      end
    end
    M.redraw()
    if M.dirty then vim.schedule(function() M.refresh() end) end
    if done then done(M.state) end
  end)
end

function M.redraw()
  pcall(vim.cmd, 'redrawtabline')
  pcall(vim.cmd, 'redrawstatus')
end

local function visual_lines(selection)
  if not selection then return nil end
  local mode = vim.fn.mode()
  if mode == 'v' or mode == 'V' or mode == '\22' then
    local start = vim.fn.getpos('v')[2]
    local finish = api.nvim_win_get_cursor(0)[1]
    if start > finish then start, finish = finish, start end
    return start, finish
  end
  local first, last = vim.fn.line("'<"), vim.fn.line("'>")
  if first > 0 and last >= first then return first, last end
  return nil
end

local function rev_side(rev, types)
  if not rev then return nil end
  if rev.type == types.LOCAL then return { source = 'working' } end
  if rev.type == types.STAGE then
    if rev.stage and rev.stage ~= 0 then return nil end
    return { source = 'index', stage = 0 }
  end
  if rev.type == types.COMMIT and rev.commit then return { source = 'commit', commit = rev.commit } end
  return nil
end

local function short(commit) return (commit or ''):sub(1, 8) end

local function diff_context()
  local ok, diffview = pcall(require, 'diffview.lib')
  if not ok then return nil end
  local current = diffview.get_current_view()
  if not current or current.nulled or not current.cur_entry or not current.cur_layout then return nil end
  local buf = api.nvim_get_current_buf()
  local side
  for _, symbol in ipairs({ 'a', 'b', 'c', 'd' }) do
    local window = current.cur_layout[symbol]
    if window and window.file and window.file.bufnr == buf then side = symbol; break end
  end
  if not side then
    return nil, 'Place the cursor on a changed file, not the Changes list'
  end
  local file = current.cur_layout[side].file
  local types = require('diffview.vcs.rev').RevType
  local left = rev_side(current.cur_entry.layout.a and current.cur_entry.layout.a.file.rev, types)
  local right = rev_side(current.cur_entry.layout.b and current.cur_entry.layout.b.file.rev, types)
  local own = rev_side(file.rev, types)
  if not own then return nil, 'This diff side has no reviewable Git revision' end
  if not right then return nil, 'The reviewed side of this diff is unavailable' end
  local title = require('agent_ui').review
    and require('agent_ui').review.tab == api.nvim_get_current_tabpage()
    and require('agent_ui').review.title or nil
  local kind
  if right.source == 'working' then kind = 'working'
  elseif right.source == 'index' then kind = 'staged'
  elseif not current.left then kind = 'history'
  else kind = 'compare' end
  local label = title or (left and left.commit and right.commit
    and (short(left.commit) .. '..' .. short(right.commit))
    or (kind == 'staged' and 'Staged changes'
      or (right.commit and ('Commit ' .. short(right.commit)) or 'Working changes')))
  return {
    root = current.adapter.ctx.toplevel,
    path = file.path,
    side = side == 'a' and 'old' or 'new',
    revision = { kind = kind, label = label, left = left, right = right },
  }
end

local function patch_line(text)
  return (text:gsub('\r$', ''))
end

local function strip_prefix(path)
  if not path then return nil end
  path = path:gsub('\t.*$', '')
  if path:sub(1, 2) == 'a/' or path:sub(1, 2) == 'b/' then return path:sub(3) end
  return path
end

local function resolve_commit(root, ref)
  if not ref or ref == '' then return nil end
  local lines = vim.fn.systemlist({ 'git', '-C', root, 'rev-parse', '--verify', ref .. '^{commit}' })
  if vim.v.shell_error ~= 0 or #lines == 0 then return nil end
  return lines[1]
end

local function mobile_context(selection, range)
  local state = ui().active() and ui().state()
  if not state or not state.patch or api.nvim_get_current_buf() ~= state.patch then return nil end
  local kind = state.kind
  if kind ~= 'working' and kind ~= 'staged' and kind ~= 'compare' then
    if kind == 'history' then
      return nil, 'Open a single commit in Changes to add a note on this phone diff'
    end
    return nil
  end
  local first, last
  if range and range[1] and range[2] then
    first, last = math.min(range[1], range[2]), math.max(range[1], range[2])
  else
    first, last = visual_lines(selection)
  end
  if not first then first = api.nvim_win_get_cursor(0)[1]; last = first end
  local lines = api.nvim_buf_get_lines(state.patch, 0, -1, false)
  if last > #lines then last = #lines end
  local old_path, new_path, old_line, new_line, section
  local mapped = {}
  for row, line in ipairs(lines) do
    if line:match('^diff %-%-git ') then
      old_path, new_path, section = nil, nil, nil
    elseif line:match('^%-%-%- ') and line ~= '--- /dev/null' then
      old_path = strip_prefix(line:sub(5))
    elseif line:match('^%+%+%+ ') and line ~= '+++ /dev/null' then
      new_path = strip_prefix(line:sub(5))
    elseif line:match('^@@ ') then
      local old_start, new_start = line:match('^@@ %-(%d+)[^+]*%+(%d+)')
      if old_start then
        old_line, new_line = tonumber(old_start), tonumber(new_start)
        section = true
      end
    elseif section then
      local prefix = line:sub(1, 1)
      if prefix == '-' then
        old_line = old_line + 1
      elseif prefix == '+' then
        new_line = new_line + 1
      elseif prefix == ' ' or line == '' then
        old_line, new_line = old_line + 1, new_line + 1
      end
    end
    if row >= first and row <= last and section then
      local prefix = line:sub(1, 1)
      local entry
      if prefix == '-' then
        entry = { side = 'old', old_line = old_line - 1, text = patch_line(line:sub(2)), old_path = old_path }
      elseif prefix == '+' then
        entry = { side = 'new', new_line = new_line - 1, text = patch_line(line:sub(2)), new_path = new_path }
      elseif prefix == ' ' or line == '' then
        entry = { side = 'both', old_line = old_line - 1, new_line = new_line - 1,
          text = patch_line(line:sub(2)), old_path = old_path, new_path = new_path }
      end
      if entry then mapped[#mapped + 1] = entry end
    end
  end
  if #mapped == 0 then return nil, 'Place the cursor on changed code, not a diff header' end
  local has_old, has_new = false, false
  for _, entry in ipairs(mapped) do
    if entry.side == 'old' then has_old = true elseif entry.side == 'new' then has_new = true end
  end
  if has_old and has_new then return nil, 'Select lines on one side of the diff' end
  local side = has_old and 'old' or 'new'
  local start, finish, excerpt = math.huge, 0, {}
  for index, entry in ipairs(mapped) do
    local number = side == 'old' and (entry.old_line or entry.new_line) or (entry.new_line or entry.old_line)
    if not number or number < 1 then return nil, 'Cannot map that diff line to a file line' end
    if entry.side ~= 'both' and entry.side ~= side then
      return nil, 'Select a range that refers to one review side'
    end
    local entry_path = side == 'old' and entry.old_path or entry.new_path
    if index > 1 and entry_path ~= (side == 'old' and mapped[1].old_path or mapped[1].new_path) then
      return nil, 'Select lines from one file'
    end
    start, finish = math.min(start, number), math.max(finish, number)
    excerpt[index] = entry.text
  end
  local path = side == 'old' and mapped[1].old_path or mapped[1].new_path
  if not path or path == '/dev/null' then return nil, 'That diff side has no file path' end
  local contiguous = finish - start + 1
  if contiguous ~= #mapped then
    return nil, 'Select one contiguous range inside a single hunk'
  end
  local root = state.review and state.review.root or require('agent_ui').project_root()
  local left, right
  if kind == 'working' then
    left, right = { source = 'index', stage = 0 }, { source = 'working' }
  elseif kind == 'staged' then
    local head = resolve_commit(root, 'HEAD')
    left = head and { source = 'commit', commit = head } or nil
    right = { source = 'index', stage = 0 }
  else
    local revision = state.review and state.review.revision or ''
    local base, target = revision:match('^(.-)%.%.(.+)$')
    if not base then return nil, 'Cannot resolve the current comparison' end
    local left_commit, right_commit = resolve_commit(root, base), resolve_commit(root, target)
    if not left_commit or not right_commit then return nil, 'Cannot resolve the current comparison commits' end
    left, right = { source = 'commit', commit = left_commit }, { source = 'commit', commit = right_commit }
  end
  local label = state.compare_title or state.review and state.review.title
    or (kind == 'working' and 'Working changes' or kind == 'staged' and 'Staged changes' or 'Compared changes')
  return {
    root = root,
    path = path,
    side = side,
    revision = { kind = kind, label = label, left = left, right = right },
    line_start = start,
    line_end = finish,
    excerpt = table.concat(excerpt, '\n'),
    anchor_ready = true,
  }
end

local function file_context()
  local buf = api.nvim_get_current_buf()
  local name = api.nvim_buf_get_name(buf)
  if vim.bo[buf].buftype ~= '' or name == '' or name:match('^%a[%w+.-]*://') then
    return nil, 'Open a file before adding a review note'
  end
  if vim.bo[buf].modified then
    return nil, 'Save the file before adding a review note'
  end
  local root = require('agent_ui').project_root()
  local path = vim.fs.relpath(root, name)
  if not path then return nil, 'The file is outside this worktree' end
  return {
    root = root,
    path = path,
    side = 'new',
    revision = { kind = 'file', label = 'Working tree', right = { source = 'working' } },
  }
end

local function last_turn_context(selection, range)
  local last_turn = require('last_turn')
  if not last_turn.is_current() then return nil end
  local info = last_turn.patch_info()
  if not info or not info.patch then
    return nil, 'Open a saved Last Turn patch before adding a note'
  end
  local first, last
  if range and range[1] and range[2] then
    first, last = math.min(range[1], range[2]), math.max(range[1], range[2])
  else
    first, last = visual_lines(selection)
  end
  if not first then first = api.nvim_win_get_cursor(0)[1]; last = first end
  local lines = api.nvim_buf_get_lines(0, 0, -1, false)
  first, last = math.max(1, math.min(first, #lines)), math.max(1, math.min(last, #lines))
  if first <= 2 then
    return nil, 'Select patch lines below the Last Turn header'
  end
  local old_path, new_path
  for row = 1, first do
    local line = lines[row]
    local old_name, new_name = line:match('^diff %-%-git a/(.*) b/(.*)$')
    if old_name then old_path, new_path = old_name, new_name end
    local left = line:match('^%-%-%- a/(.*)$')
    local right = line:match('^%+%+%+ b/(.*)$')
    if left then old_path = left end
    if right then new_path = right end
  end
  local has_old, has_new = false, false
  for row = first, last do
    local line = lines[row]
    if line:match('^diff ') or line:match('^index ') or line:match('^@@ ') or line:match('^%-%-%- ')
      or line:match('^%+%+%+ ') or line:match('^new file ') or line:match('^deleted file ') then
      return nil, 'Select changed or context lines, not patch headers'
    end
    local prefix = line:sub(1, 1)
    if prefix == '+' then has_new = true
    elseif prefix == '-' then has_old = true
    elseif prefix ~= ' ' and line ~= '' then
      return nil, 'Select changed or context lines inside one patch hunk'
    end
  end
  if has_old and has_new then return nil, 'Select lines on one side of the Last Turn patch' end
  local side = has_old and 'old' or 'new'
  local path = side == 'old' and (old_path or new_path) or (new_path or old_path)
  if not path then return nil, 'Cannot identify the file for this patch section' end
  local patch_side = { source = 'patch', patch = info.patch }
  return {
    root = last_turn.worktree(),
    path = path,
    side = side,
    revision = {
      kind = 'last-turn',
      label = info.label,
      left = patch_side,
      right = patch_side,
      iteration = info.id,
    },
    line_start = first,
    line_end = last,
    excerpt = table.concat(vim.list_slice(lines, first, last), '\n'),
    anchor_ready = true,
    patch = true,
  }
end

function M.context(selection, range)
  local agent = require('agent_ui')
  if agent.inline_picker and not agent.inline_picker.closed then
    return nil, 'Open Changes and select the file to comment on this diff'
  end
  local context, error = last_turn_context(selection, range)
  if context then return context end
  if error then return nil, error end
  context, error = diff_context()
  if context == nil and error then
    local buf = api.nvim_get_current_buf()
    local name = api.nvim_buf_get_name(buf)
    if vim.bo[buf].filetype ~= 'DiffviewFiles' and vim.bo[buf].filetype ~= 'DiffviewFileHistory'
      and not name:match('^diffview://') then
      error = nil -- A plain file in a tab that also has a Diffview view.
    end
    if error then return nil, error end
  end
  if not context then context, error = mobile_context(selection, range) end
  if context == nil and error then return nil, error end
  if not context then context, error = file_context() end
  if not context then return nil, error end
  if context.anchor_ready then return context end
  local first, last
  if range and range[1] and range[2] then
    first, last = math.min(range[1], range[2]), math.max(range[1], range[2])
  else
    first, last = visual_lines(selection)
  end
  if not first then first = api.nvim_win_get_cursor(0)[1]; last = first end
  local count = api.nvim_buf_line_count(0)
  first, last = math.max(1, math.min(first, count)), math.max(1, math.min(last, count))
  local lines = api.nvim_buf_get_lines(0, first - 1, last, false)
  context.line_start, context.line_end = first, last
  context.excerpt = table.concat(lines, '\n')
  return context
end

function M.close()
  local state = M.form
  M.form = nil
  if not state then return end
  for _, win in ipairs({ state.text_win, state.preview_win, state.footer_win }) do
    if win and api.nvim_win_is_valid(win) then pcall(api.nvim_win_close, win, true) end
  end
  for _, buf in ipairs({ state.text_buf, state.preview_buf, state.footer_buf }) do
    if buf and api.nvim_buf_is_valid(buf) then pcall(api.nvim_buf_delete, buf, { force = true }) end
  end
  if state.origin and api.nvim_win_is_valid(state.origin) then
    pcall(api.nvim_set_current_win, state.origin)
  end
end

local open_form

local function focus_text()
  local state = M.form
  if state and api.nvim_win_is_valid(state.text_win) then
    api.nvim_set_current_win(state.text_win)
    vim.cmd.startinsert()
  end
end

function M.cancel()
  local state = M.form
  if not state or not api.nvim_buf_is_valid(state.text_buf) then return end
  local text = table.concat(api.nvim_buf_get_lines(state.text_buf, 0, -1, false), '\n')
  if text:match('^%s*$') then M.close(); return end
  ui().actions({
    { label = 'Keep editing', icon = '✎', action = function() end },
    { label = 'Discard draft', icon = '×', action = function() M.close() end },
  }, 'Discard this note?', nil, nil, nil, function() vim.schedule(focus_text) end)
end

local function save_form()
  local state = M.form
  if not state or not api.nvim_buf_is_valid(state.text_buf) then return end
  local lines = api.nvim_buf_get_lines(state.text_buf, 0, -1, false)
  local text = table.concat(lines, '\n')
  if text:match('^%s*$') then
    feedback('Write a note before saving')
    vim.schedule(function()
      if M.form == state and api.nvim_win_is_valid(state.text_win) then
        api.nvim_set_current_win(state.text_win)
        vim.cmd.startinsert()
      end
    end)
    return
  end
  local payload = {
    path = state.context.path,
    side = state.context.side,
    line_start = state.context.line_start,
    line_end = state.context.line_end,
    excerpt = state.context.excerpt,
    text = text,
    revision = state.context.revision,
  }
  local root = state.context.root
  local function add_note()
    run({ 'pln', 'note', 'add' }, root, vim.json.encode(payload), function(code, _, _, stderr)
      if code ~= 0 then
        feedback('Note was not saved: ' .. vim.trim(stderr))
        vim.schedule(function() open_form(state.context, text) end)
        return
      end
      M.invalidate()
      feedback('Draft saved · not sent')
    end)
  end
  M.close()
  if state.context.revision.kind == 'last-turn' and state.context.revision.iteration then
    run({ 'pln', 'turn', 'reference', state.context.revision.iteration }, root, nil,
      function(code, _, _, stderr)
        if code ~= 0 then
          feedback('Cannot retain this Last Turn revision: ' .. vim.trim(stderr))
          vim.schedule(function() open_form(state.context, text) end)
          return
        end
        add_note()
      end)
  else
    add_note()
  end
end

local function layout_form(state)
  if not (state.text_win and api.nvim_win_is_valid(state.text_win)
    and state.preview_win and api.nvim_win_is_valid(state.preview_win)
    and state.footer_win and api.nvim_win_is_valid(state.footer_win)) then return end
  local mobile = ui().active()
  local width = mobile and vim.o.columns or math.min(84, math.max(30, vim.o.columns - 8))
  local height = mobile and (vim.o.lines - vim.o.cmdheight) or math.min(22, vim.o.lines - 6)
  local preview = math.max(3, math.min(math.max(1, #state.context.excerpt_lines), math.floor(height / 4)))
  local top = mobile and 0 or math.max(1, math.floor((vim.o.lines - height) / 2) - 1)
  local col = mobile and 0 or math.floor((vim.o.columns - width) / 2)
  local text_height = math.max(4, height - preview - 3)
  local preview_config = { relative = 'editor', row = top, col = col, width = width, height = preview,
    border = 'none', style = 'minimal', focusable = false, zindex = 100 }
  local text_config = { relative = 'editor', row = top + preview, col = col, width = width, height = text_height,
    border = 'none', style = 'minimal', zindex = 100 }
  local footer_config = { relative = 'editor', row = top + preview + text_height, col = col, width = width,
    height = 3, border = 'none', style = 'minimal', zindex = 100 }
  api.nvim_win_set_config(state.preview_win, preview_config)
  api.nvim_win_set_config(state.text_win, text_config)
  api.nvim_win_set_config(state.footer_win, footer_config)
  local buttons = {}
  local left = math.max(10, math.floor((width - 1) * 2 / 3))
  local right = math.max(8, width - left)
  local save = ui().button_lines('Save draft', left, ui().icon('Save'))
  local cancel = ui().button_lines('Cancel', right, ui().icon('Close'))
  for row = 1, 3 do buttons[row] = save[row] .. cancel[row] end
  vim.bo[state.footer_buf].modifiable = true
  api.nvim_buf_set_lines(state.footer_buf, 0, -1, false, buttons)
  vim.bo[state.footer_buf].modifiable = false
  state.save_last = left
end

local function footer_click()
  local state = M.form
  if not state or not api.nvim_win_is_valid(state.footer_win) then return end
  local pos = vim.fn.getmousepos()
  if pos.winid ~= state.footer_win then return end
  if pos.wincol <= (state.save_last or 0) then save_form() else M.cancel() end
end

open_form = function(context, initial)
  M.close()
  local origin = api.nvim_get_current_win()
  if ui().active() then
    local current = ui().state()
    if current and current.win and api.nvim_win_is_valid(current.win) then origin = current.win end
  end
  local raw = vim.split(context.excerpt, '\n', { plain = true })
  local excerpt_lines = {}
  local width = #tostring(context.line_end)
  for index, line in ipairs(raw) do
    if index > 6 then break end
    excerpt_lines[#excerpt_lines + 1] = ('%' .. width .. 'd │ %s'):format(context.line_start + index - 1, line)
  end
  if #raw > 6 then excerpt_lines[#excerpt_lines + 1] = string.rep(' ', width + 3) .. '…' end
  context.excerpt_lines = excerpt_lines
  local mobile = ui().active()
  local width = mobile and vim.o.columns or math.min(84, math.max(30, vim.o.columns - 8))
  local height = mobile and (vim.o.lines - vim.o.cmdheight) or math.min(22, vim.o.lines - 6)
  local preview_height = math.max(3, math.min(math.max(1, #excerpt_lines), math.floor(height / 4)))
  local top = mobile and 0 or math.max(1, math.floor((vim.o.lines - height) / 2) - 1)
  local col = mobile and 0 or math.floor((vim.o.columns - width) / 2)
  local text_height = math.max(4, height - preview_height - 3)
  local preview_buf = api.nvim_create_buf(false, true)
  vim.bo[preview_buf].bufhidden = 'wipe'
  vim.bo[preview_buf].modifiable = true
  api.nvim_buf_set_lines(preview_buf, 0, -1, false, excerpt_lines)
  vim.bo[preview_buf].modifiable = false
  local preview_win = api.nvim_open_win(preview_buf, false, {
    relative = 'editor', row = top, col = col, width = width, height = preview_height,
    border = 'none', style = 'minimal', focusable = false, zindex = 100,
  })
  local side = context.side == 'old' and 'old side' or (context.side == 'new' and 'new side' or 'file')
  local location = context.patch
    and ('%s · patch lines %d-%d'):format(context.path, context.line_start, context.line_end)
    or ('%s:%d-%d'):format(context.path, context.line_start, context.line_end)
  vim.wo[preview_win].winbar = (' Note · %s · %s '):format(location, side)
  vim.wo[preview_win].wrap = false
  vim.wo[preview_win].number = false
  vim.wo[preview_win].signcolumn = 'no'
  vim.wo[preview_win].winhighlight = 'Normal:NormalFloat,WinBar:Title,WinBarNC:Title'

  local text_buf = api.nvim_create_buf(false, true)
  vim.bo[text_buf].bufhidden = 'wipe'
  vim.bo[text_buf].filetype = 'text'
  if initial and initial ~= '' then
    api.nvim_buf_set_lines(text_buf, 0, -1, false, vim.split(initial, '\n', { plain = true }))
  end
  local text_win = api.nvim_open_win(text_buf, false, {
    relative = 'editor', row = top + preview_height, col = col, width = width,
    height = text_height, border = 'none', style = 'minimal', zindex = 100,
  })
  vim.wo[text_win].winbar = ' Comment · ' .. context.revision.label .. ' · draft only'
    .. (mobile and ' ' or ' · Ctrl-S Save ')
  vim.wo[text_win].wrap = true
  vim.wo[text_win].linebreak = true
  vim.wo[text_win].number = false
  vim.wo[text_win].relativenumber = false
  vim.wo[text_win].signcolumn = 'no'
  vim.wo[text_win].foldcolumn = '0'
  vim.wo[text_win].winhighlight = 'Normal:NormalFloat,WinBar:Title,WinBarNC:Title'

  local footer_buf = api.nvim_create_buf(false, true)
  vim.bo[footer_buf].bufhidden = 'wipe'
  local footer_win = api.nvim_open_win(footer_buf, false, {
    relative = 'editor', row = top + preview_height + text_height, col = col,
    width = width, height = 3, border = 'none', style = 'minimal', zindex = 100,
  })
  vim.w[footer_win].agent_note_footer = true
  M.form = { context = context, preview_buf = preview_buf, preview_win = preview_win,
    text_buf = text_buf, text_win = text_win, footer_buf = footer_buf, footer_win = footer_win,
    origin = origin }
  layout_form(M.form)
  for _, key in ipairs({ '<C-s>', '<D-s>' }) do
    vim.keymap.set({ 'n', 'i' }, key, save_form, { buffer = text_buf, desc = 'Save review note' })
  end
  vim.keymap.set('n', '<Esc>', M.cancel, { buffer = text_buf, desc = 'Cancel review note' })
  vim.keymap.set('n', '<LeftMouse>', '<Cmd>startinsert<CR>', { buffer = text_buf, desc = 'Write review note' })
  vim.keymap.set('n', '<LeftMouse>', footer_click, { buffer = footer_buf, expr = false })
  vim.api.nvim_create_autocmd('WinClosed', {
    once = true, callback = function(args)
      local win = tonumber(args.match)
      if M.form and (win == M.form.text_win or win == M.form.footer_win) then
        vim.schedule(function() if M.form then M.close() end end)
      end
    end,
  })
  vim.schedule(function()
    if M.form and api.nvim_win_is_valid(M.form.text_win) then
      api.nvim_set_current_win(M.form.text_win)
      vim.cmd.startinsert()
    end
  end)
end

function M.compose(selection, initial, range)
  if selection == nil then selection = false end
  local context, error = M.context(selection, range)
  if not context then
    feedback(error or 'No reviewable code at the cursor')
    return
  end
  -- Open floats outside an RPC request; embedded editors otherwise cannot
  -- acknowledge the request while a focusable float is being created.
  vim.schedule(function() open_form(context, initial) end)
end

function M.relayout()
  if M.form then layout_form(M.form) end
end

-- Exposed for checks; the editor UI binds this to Save and C-s.
function M.save() save_form() end

local function draft_label(draft)
  local mark = draft.selected and '[x]' or '[ ]'
  local first = (draft.text or ''):match('[^\n]+') or ''
  local status = ''
  if draft.unavailable then status = '! '
  elseif draft.changed then status = '● '
  elseif draft.status == 'sending' then status = '… ' end
  return ('%s %s%s:%d-%d · %s'):format(mark, status, draft.path,
    draft.line_start, draft.line_end, first)
end

local function target_label(recipient)
  if not recipient then return nil end
  return recipient.host .. ' ' .. (recipient.session or ''):sub(1, 8)
end

local function send_ids(ids, root, target)
  run({ 'pln', 'note', 'send' }, root, vim.json.encode({ ids = ids }),
    function(code, value, _, stderr)
      if code ~= 0 then feedback('Send failed: ' .. vim.trim(stderr)); return end
      if value and value.status == 'accepted' then
        feedback(('Sent %d note(s) to %s'):format(#ids, target or 'the assigned agent'))
      elseif value and value.status == 'pending' then
        feedback('An earlier batch is awaiting confirmation; retry it first')
      elseif value and value.status == 'unconfirmed' then
        feedback('Delivery not confirmed; retry in Notes reuses the same message')
      else
        feedback((value and value.message) or 'Nothing was sent')
      end
      M.force, M.state.at = true, 0
      M.list()
    end)
end

function M.confirm_send(ids, data, root)
  local target = target_label(data.recipient)
  if not target then
    ui().actions({
      { label = 'Choose an agent…', icon = '✎', action = function()
        require('browser_review').choose_agent(root, feedback, function(ok)
          M.force, M.state.at = true, 0
          if ok then M.list() else M.redraw() end
        end, true)
      end },
      { label = 'Review notes', icon = '✎', action = function() M.list() end },
      { label = 'Close', icon = '×', action = function() end },
    }, 'No agent assigned · drafts stay unsent', function() M.list() end)
    return
  end
  local total = #(data.drafts or {})
  local changed = 0
  for _, draft in ipairs(data.drafts or {}) do
    if draft.selected and (draft.changed or draft.unavailable) then changed = changed + 1 end
  end
  local title = ('Send %d of %d %s?'):format(#ids, total, total == 1 and 'note' or 'notes')
  if changed > 0 then
    title = title .. (' · %d changed, original code kept'):format(changed)
  end
  ui().actions({
    { label = 'Review notes', icon = '✎', action = function() M.list() end },
    { label = ('Send %d to %s'):format(#ids, target), icon = '↗', action = function()
      send_ids(ids, root, target)
    end },
    { label = 'Cancel', icon = '×', action = function() end },
  }, title, function() M.list() end)
end

function M.render(data)
  local entries = {}
  local root = data.worktree or M.worktree()
  if #(data.pending or {}) > 0 then
    local pending = data.pending[1]
    entries[#entries + 1] = {
      label = ('Retry delivery · %d note(s)'):format(pending.count or 0), icon = '↻',
      action = function()
        run({ 'pln', 'note', 'retry' }, root, '{}', function(code, value, _, stderr)
          if code ~= 0 then feedback('Retry failed: ' .. vim.trim(stderr)); return end
          if value and value.status == 'accepted' then
            feedback('Feedback sent to the assigned agent')
          else
            feedback('Delivery not confirmed; the saved receipt was retained')
          end
          M.force, M.state.at = true, 0
          M.list()
        end)
      end,
    }
    entries[#entries + 1] = {
      label = 'Discard pending batch…', icon = '×',
      action = function()
        ui().actions({
          { label = 'Discard and keep notes unsent', action = function()
            run({ 'pln', 'note', 'discard' }, root, '{}', function(code, value, _, stderr)
              if code ~= 0 then feedback('Discard failed: ' .. vim.trim(stderr)); return end
              feedback(value and value.warning or 'Pending batch discarded')
              M.force, M.state.at = true, 0
              M.list()
            end)
          end },
          { label = 'Cancel', action = function() M.list() end },
        }, 'Discard pending delivery?', function() M.list() end)
      end,
    }
  end
  local selected = 0
  for _, draft in ipairs(data.drafts or {}) do
    if draft.selected then selected = selected + 1 end
    entries[#entries + 1] = {
      label = draft_label(draft), icon = '✎',
      action = function()
        if draft.status ~= 'draft' then
          feedback('This note is in the pending batch; retry or discard it')
          return
        end
        run({ 'pln', 'note', 'update' }, root,
          vim.json.encode({ id = draft.id, selected = not draft.selected }), function(code, _, _, stderr)
            if code ~= 0 then feedback('Cannot update note: ' .. vim.trim(stderr)); return end
            M.force, M.state.at = true, 0
            M.list()
          end)
      end,
    }
  end
  if #(data.drafts or {}) == 0 then
    entries[#entries + 1] = { label = 'No unsent editor notes', icon = '✓', action = function() end }
  end
  if not data.recipient then
    entries[#entries + 1] = { label = 'Choose an agent…', icon = '✎', action = function()
      require('browser_review').choose_agent(root, feedback, function(ok)
        M.force, M.state.at = true, 0
        if ok then M.list() else M.redraw() end
      end, true)
    end }
  end
  if selected > 0 and #(data.pending or {}) == 0 and data.recipient then
    table.insert(entries, 1, { label = ('Send %d'):format(selected), icon = '↗', action = function()
      local ids = {}
      for _, draft in ipairs(data.drafts or {}) do
        if draft.selected then ids[#ids + 1] = draft.id end
      end
      M.confirm_send(ids, data, root)
    end })
  end
  entries[#entries + 1] = { label = 'Close', icon = '×', action = function() end }
  local changed = 0
  for _, draft in ipairs(data.drafts or {}) do
    if draft.changed or draft.unavailable then changed = changed + 1 end
  end
  local title
  if #(data.pending or {}) > 0 then
    title = ('Notes · pending delivery · %d note(s)'):format(#(data.drafts or {}))
  else
    title = ('Notes · %d selected of %d'):format(selected, #(data.drafts or {}))
    if changed > 0 then title = title .. (' · %d changed'):format(changed) end
  end
  if data.recipient then
    title = title .. ' · ' .. data.recipient.host .. ' ' .. (data.recipient.session or ''):sub(1, 8)
  else
    title = title .. ' · no agent assigned'
  end
  ui().actions(entries, title, nil, nil, nil, function() M.redraw() end)
end

function M.send_selected()
  if not M.available() then feedback('Install Tessera Review to send editor notes'); return end
  local root = M.worktree()
  run({ 'pln', 'note', 'list', '--json' }, root, nil, function(code, value, _, stderr)
    if code ~= 0 or not value then feedback('Cannot inspect notes: ' .. vim.trim(stderr)); return end
    value = normalize(value)
    if #(value.pending or {}) > 0 then
      feedback('A batch is awaiting delivery confirmation; retry or discard it in Notes')
      M.list()
      return
    end
    local ids = {}
    for _, draft in ipairs(value.drafts or {}) do
      if draft.selected and draft.status == 'draft' then ids[#ids + 1] = draft.id end
    end
    if #ids == 0 then feedback('No selected unsent editor notes'); return end
    M.confirm_send(ids, value, root)
  end)
end

function M.list()
  if not M.available() then feedback('Install Tessera Review to use editor notes'); return end
  local root = M.worktree()
  run({ 'pln', 'note', 'list', '--json' }, root, nil, function(code, value, _, stderr)
    if code ~= 0 or not value then feedback('Cannot list notes: ' .. vim.trim(stderr)); return end
    value = normalize(value)
    value.worktree = value.worktree or root
    M.state.count = #(value.drafts or {})
    M.state.recipient = value.recipient
    M.state.at = vim.uv.now()
    M.render(value)
  end)
end

function M.setup()
  _G.TesseraNotes = M
  vim.api.nvim_create_user_command('ReviewNote', function(args)
    M.compose(false, nil, args.range > 0 and { args.line1, args.line2 } or nil)
  end, { range = true })
  vim.api.nvim_create_user_command('ReviewNotes', M.list, {})
  vim.api.nvim_create_user_command('ReviewSend', M.send_selected, {})
  vim.keymap.set({ 'n', 'x' }, '<leader>nc', function() M.compose(vim.fn.mode() == 'v' or vim.fn.mode() == 'V' or vim.fn.mode() == '\22') end,
    { desc = 'Add review note' })
  vim.keymap.set('n', '<leader>nn', M.list, { desc = 'Review notes' })
  vim.keymap.set('n', '<leader>nS', M.send_selected, { desc = 'Send selected review notes' })
  vim.api.nvim_create_autocmd('VimResized', { callback = function() if M.form then M.relayout() end end })
end

return M