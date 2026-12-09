local M = { mode = vim.env.NVIM_UI or 'auto', mobile = false, states = {}, desktop = {}, file_states = {}, file_returns = {} }
local api = vim.api
local toolbar_ns = api.nvim_create_namespace('AgentMobileToolbar')
local tree_ns = api.nvim_create_namespace('AgentMobileTree')
local tabs_ns = api.nvim_create_namespace('AgentMobileTabs')
local panel_ns = api.nvim_create_namespace('AgentMobilePanel')
local ui
local draw_buttons
local icons = {
  Files = '▤', File = '▤', Find = '⌕', ['Find file'] = '⌕', ['Find files'] = '⌕',
  Search = '⌕', ['Search project'] = '⌕', Changes = '⑂', ['Staged changes'] = '⑂',
  Branch = '⑂', ['Compare branches'] = '⑂', Git = '⑂', Staged = '⑂', ['File history'] = '↶', ['Edit file'] = '✎',
  Review = '↗', ['Review scope'] = '▷', ['Changes mode'] = '▷', Unpushed = '⇡', Uncommitted = '●',
  Working = '⑂', Commits = '↶', ['Inbox'] = '✉', Plannotator = '↗', ['Plannotator in browser'] = '↗',
  Terminal = '>_', Term = '>_', More = '⋯', Save = '↓', ['Save as'] = '↓',
  Editor = '‹', Code = '‹', Back = '‹', Up = '↑', ['Parent folder'] = '↑',
  Path = '⧉', ['Copy full path'] = '⧉', ['Copy relative path'] = '⧉', Copy = '⧉',
  Paste = '▣', Cut = '✂', ['Ctrl-C'] = '■', ['Ctrl-C: Stop command'] = '■',
  Layout = '▦', ['Switch layout'] = '▦', General = '☷', App = '☷', Usage = '$',
  ['Codex usage'] = '$', ['Claude usage'] = '$',
  ['New file'] = '+', ['New file in folder'] = '+', ['New folder'] = '+',
  ['Reopen closed file'] = '↶', ['Close file'] = '×', Close = '×',
  Rename = '✎', Delete = '×', Refresh = '↻', ['Project root'] = '⌂', Clipboard = '⧉',
  ['Preview hunk'] = '▧', ['Previous change'] = '↑', ['Next change'] = '↓',
  ['Stage hunk at editor cursor'] = '+', ['Blame line'] = '↶',
  ['Show toolbar'] = '▦', ['Hide toolbar'] = '▦', Hide = '▦',
  Auto = '↔', Mobile = '▯', Desktop = '▣',
  Note = '✎', Notes = '▤', ['Add note'] = '✎', ['Last Turn'] = '◷', Files = '≡',
  History = '↶', ['Last Turn history'] = '↶', ['Last Turn files'] = '≡',
  Running = '●', ['New changes'] = '!', New = '!', Pending = '!', Completed = '✓',
  Interrupted = '■', Failed = '×', Incomplete = '?',
}
function M.icon(label)
  return icons[label] or (label:match('· web') and '↗') or (label:match('%(web%)') and '↗')
    or (label:match('· editor') and '⑂') or (label:match('^Notes') and '▤')
    or (label:match('^Open files') and '▤') or (label:match('^Send notes') and '↗')
    or (label:match('^Last Turn') and '◷')
    or (label:match('^New changes') and '!')
    or (label:match('^Running') and '●')
    or (label:match('^Next %d') and '›')
    or (label:match('^PDF: Previous') and '‹') or (label:match('^PDF: Next') and '›')
    or (label:match('^Markdown:') and '▧') or icons[label:gsub(' ✓$', '')]
end
function M.button_label(label)
  local icon = M.icon(label)
  return icon and (icon .. ' ' .. label) or label
end

local badge_groups = {
  running = 'TesseraRunning',
  pending = 'TesseraPending',
  changed = 'TesseraChanged',
  new_changes = 'TesseraNewChanges',
  completed = 'TesseraCompleted',
  muted = 'TesseraMuted',
}

function M.badge(text, kind)
  local group = badge_groups[kind] or badge_groups.muted
  return '%#' .. group .. '# ' .. text .. ' %*'
end

local function define_highlights()
  for name, link in pairs({
    TesseraRunning = 'DiagnosticInfo',
    TesseraPending = 'DiagnosticWarn',
    TesseraChanged = 'DiagnosticWarn',
    TesseraNewChanges = 'DiagnosticWarn',
    TesseraCompleted = 'DiagnosticOk',
    TesseraMuted = 'Comment',
    AgentWinBarButton = 'Title',
    AgentKeyboardFocus = 'Visual',
    AgentActionPanelSelection = 'Visual',
    SnacksPickerListCursorLine = 'Visual',
  }) do
    pcall(api.nvim_set_hl, 0, name, { link = link, default = true })
  end
end

local function stop_input()
  if vim.fn.mode():find('^[iRt]') then vim.cmd.stopinsert() end
end
local function valid(win) return win and api.nvim_win_is_valid(win) end
local function resume_input(win)
  vim.schedule(function()
    if valid(win) and api.nvim_get_current_win() == win then
      local buf = api.nvim_win_get_buf(win)
      if vim.bo[buf].buftype ~= 'terminal' and not vim.bo[buf].modifiable then return end
      api.nvim_feedkeys(api.nvim_replace_termcodes('<C-\\><C-n>i', true, false, true), 'ni', false)
    end
  end)
end
local function is_file(buf)
  return api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype == '' and not api.nvim_buf_get_name(buf):match('^diffview://')
end
function M.tabs_height() return vim.o.lines < 11 and 2 or 3 end
local function base_chrome(state)
  local available = math.max(1, vim.o.lines - vim.o.cmdheight - 1)
  local compact = available < 15
  local navigation = state.kind ~= 'editor' and available >= 6 and 3 or 0
  local tabs = compact and state.kind ~= 'editor' and 0 or M.tabs_height()
  local review = state.kind == 'working' or state.kind == 'staged' or state.kind == 'compare' or state.kind == 'history'
  local toolbar = compact and not review and (state.kind ~= 'editor' or not state.show_tools) and 0 or 3
  if compact and state.kind ~= 'editor' and available - toolbar < (state.kind == 'files' and 6 or 4) then toolbar = 0 end
  if available - tabs - toolbar - navigation < 1 then toolbar = 0 end
  if compact and available - tabs - navigation < 3 then tabs = 0 end
  tabs = math.min(tabs, math.max(0, available - 1))
  local height = math.max(1, available - tabs - toolbar - navigation)
  local padding = state.kind == 'files' and height >= 3 and height % 3 or 0
  return { compact = compact, tabs = tabs, toolbar = toolbar, top = tabs + toolbar,
    height = height - padding, padding = padding, navigation = navigation }
end
-- The action panel is chrome, not an overlay: reserve rows out of the content
-- area so the editor, toolbar and navigation stay visible and clickable.
local function panel_metrics(state, base)
  local data = state.panel_data
  if not data then return 0 end
  local header, card = data.base_header_height or data.header_height or 3,
    data.base_card_height or data.card_height or 3
  data.header_height, data.card_height = header, card
  local available, navigation = base.height, base.navigation or 0
  local function capacity(avail)
    return math.max(0, avail - (avail >= 8 and 2 or 1))
  end
  local function paged(avail, size, head)
    local visible = math.floor((capacity(avail) - head) / size) * size
    if visible < size then return nil end
    return head + visible, visible
  end
  local function all(avail, size, head)
    local wanted = head + #data.entries * size
    if wanted > capacity(avail) then return nil end
    return wanted, #data.entries * size
  end
  local function choose(avail)
    if data.layout_menu then
      -- Layout has only a few choices; prefer keeping all of them on screen.
      for size = card, 1, -1 do
        local total, rows = all(avail, size, header)
        if total then data.card_height = size; return total, rows end
      end
      return nil
    end
    return paged(avail, card, header)
  end
  local total, rows = choose(available)
  local used_navigation = false
  -- When cards cannot fit beside the navigation strip, borrow that strip
  -- rather than shrinking touch targets or covering the content.
  if not total and navigation > 0 then
    total, rows = choose(available + navigation)
    used_navigation = total ~= nil
  end
  if not total and card > 1 then
    data.card_height, card = 1, 1
    total, rows = choose(available)
    if not total and navigation > 0 then
      total, rows = choose(available + navigation)
      used_navigation = total ~= nil
    end
  end
  if not total and header > 1 then
    data.header_height, header = 1, 1
    total, rows = choose(available)
    if not total and navigation > 0 then
      total, rows = choose(available + navigation)
      used_navigation = total ~= nil
    end
  end
  if used_navigation then
    base.navigation, base.height = 0, available + navigation
  end
  data.rows_visible, data.panel_height = rows or 0, total or 0
  return total or 0
end
function M.chrome(state)
  state = state or M.state() or { kind = 'editor' }
  local chrome = base_chrome(state)
  local panel = panel_metrics(state, chrome)
  chrome.panel = panel
  if panel > 0 then
    chrome.height = math.max(1, chrome.height - panel)
    chrome.padding = 0
  end
  return chrome
end
local function geometry(state)
  local chrome = M.chrome(state)
  return { relative = 'editor', row = chrome.top, col = 0, width = vim.o.columns,
    height = chrome.height,
    border = 'none', focusable = true, mouse = true, zindex = 20 }
end
function M.active() return M.mobile end
function M.resume_input(win) resume_input(win) end
function M.state() return M.states[api.nvim_get_current_tabpage()] end
function M.capture_desktop()
  if M.mobile or #api.nvim_list_uis() == 0 or ui.active_picker then return end
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if api.nvim_win_get_config(win).relative ~= '' then return end
  end
  local saved = { restore = vim.fn.winrestcmd(), columns = vim.o.columns, lines = vim.o.lines, panels = {} }
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if api.nvim_win_get_config(win).relative == '' then
      local buf = api.nvim_win_get_buf(win)
      local ft = vim.bo[buf].filetype
      if ft == 'neo-tree' or ft == 'agent-activity' then saved.panels[win] = { width = api.nvim_win_get_width(win) }
      elseif vim.bo[buf].buftype == 'terminal' then saved.panels[win] = { height = api.nvim_win_get_height(win) } end
    end
  end
  M.desktop[api.nvim_get_current_tabpage()] = saved
end

function M.remember(state)
  local buf = api.nvim_win_get_buf(state.win)
  if is_file(buf) then
    state.buf = buf
    state.view = api.nvim_win_call(state.win, vim.fn.winsaveview)
    state.kind = 'editor'
  end
end
function M.remember_files(state)
  if state.kind ~= 'files' or not valid(state.win) then return end
  local tree = require('neo-tree.sources.manager').get_state_for_window(state.win)
  if tree and tree.tree then
    local node = tree.tree:get_node(api.nvim_win_get_cursor(state.win)[1])
    if not node then return end
    local _, first = tree.tree:get_node(node:get_id())
    local dir = ui.file_directory()
    state.files = { path = tree.path, workspace = vim.fs.root(dir, '.git') or dir,
      selected = node and node:get_id(), view = api.nvim_win_call(state.win, vim.fn.winsaveview),
      top = (tree.tree:get_node(vim.fn.line('w0', state.win)) or node):get_id(),
      row = first and api.nvim_win_get_cursor(state.win)[1] - first or 1 }
    M.file_states[api.nvim_get_current_tabpage()] = state.files
  end
end
function M.restore_files_view(tree, saved, mobile)
  if not tree or not tree.tree or not valid(tree.winid) then return false end
  local _, line = tree.tree:get_node(saved.selected)
  if not line then return false end
  local restored = vim.deepcopy(saved.view or {})
  restored.lnum, restored.col = line + (mobile and (saved.row or 1) or 0), 0
  if saved.top then local _, top = tree.tree:get_node(saved.top); restored.topline = top or line end
  api.nvim_win_call(tree.winid, function() vim.fn.winrestview(restored) end)
  return true
end
function M.decorate(state)
  if not valid(state.win) then return end
  local desired, actual = geometry(state), api.nvim_win_get_config(state.win)
  if desired.width ~= actual.width or desired.height ~= actual.height or desired.row ~= actual.row then api.nvim_win_set_config(state.win, desired) end
  vim.w[state.win].agent_mobile_main = true
  vim.wo[state.win].winbar = ''
  vim.wo[state.win].number = false
  vim.wo[state.win].relativenumber = false
  vim.wo[state.win].signcolumn = 'no'
  vim.wo[state.win].wrap = state.kind ~= 'files'
  vim.wo[state.win].linebreak = true
  vim.wo[state.win].scrolloff = state.kind == 'files' and 0 or 1
  vim.wo[state.win].winhighlight = 'Normal:Normal,NormalNC:Normal'
  M.tabs(state)
  M.toolbar(state)
  M.panel(state)
  M.navigation(state)
  M.status(state)
  M.tree_cards(state)
end
function M.tree_selection(state)
  if not state.tree or not valid(state.winid) then return end
  api.nvim_buf_clear_namespace(state.bufnr, tree_ns, 0, -1)
  local _, first, last = state.tree:get_node(api.nvim_win_get_cursor(state.winid)[1])
  if not first then return end
  -- Keep complete cards at both edges of the viewport, including wheel scrolling.
  local height = api.nvim_win_get_height(state.winid)
  if last - first == 2 and height >= 3 then
    api.nvim_win_call(state.winid, function()
      local view = vim.fn.winsaveview()
      local top = view.topline
      local _, start = state.tree:get_node(top)
      top = start or top
      if first < top then top = first end
      if last >= top + height then top = math.max(1, last - height + 1) end
      if view.topline ~= top then view.topline = top; vim.fn.winrestview(view) end
    end)
  end
  for row = first, last do
    api.nvim_buf_set_extmark(state.bufnr, tree_ns, row - 1, 0, { line_hl_group = 'NeoTreeCursorLine' })
  end
end
function M.tree_cards(main)
  if main.kind ~= 'files' then return end
  local state = require('neo-tree.sources.manager').get_state_for_window(main.win)
  if not state or not state.tree then return end
  local tree, width = state.tree, api.nvim_win_get_width(main.win)
  if not tree.agent_mobile_prepare then
    -- The pinned NuiTree supports multiline nodes; Neo-tree exposes no row-height option.
    tree.agent_mobile_prepare = tree._.prepare_node
    tree._.prepare_node = function(node, parent)
      local line = tree.agent_mobile_prepare(node, parent)
      local active = valid(state.winid) and M.states[api.nvim_win_get_tabpage(state.winid)]
      if not line or not M.mobile or not active or active.kind ~= 'files' or active.win ~= state.winid
        or (node.type ~= 'file' and node.type ~= 'directory') then return line end
      local size = api.nvim_win_get_width(state.winid)
      local card = M.button_lines(line:content(), size)
      local Line = require('nui.line')
      local middle = Line()
      if line:width() <= size - 2 then
        middle:append('│', 'NeoTreeIndentMarker')
        middle:append(line)
        middle:append(string.rep(' ', size - 2 - line:width()))
        middle:append('│', 'NeoTreeIndentMarker')
      else
        middle:append(card[2], node.type == 'directory' and 'NeoTreeDirectoryName' or 'NeoTreeFileName')
      end
      local top, bottom = Line(), Line()
      top:append(card[1], 'NeoTreeIndentMarker')
      bottom:append(card[3], 'NeoTreeIndentMarker')
      return { top, middle, bottom }
    end
    vim.keymap.set('n', '<Left>', function()
      local active = M.state()
      if not M.mobile or not active or active.win ~= api.nvim_get_current_win() then
        api.nvim_feedkeys(api.nvim_replace_termcodes('<Left>', true, false, true), 'n', false); return
      end
      local node, nodes = tree:get_node(), tree:get_nodes()
      if node and nodes[1] and node:get_id() == nodes[1]:get_id() then
        M.parent()
      else
        api.nvim_feedkeys(api.nvim_replace_termcodes('<Left>', true, false, true), 'n', false)
      end
    end, { buffer = state.bufnr, desc = 'Collapse, select parent or leave the root' })
    for _, item in ipairs({ { 'j', 1 }, { '<Down>', 1 }, { 'k', -1 }, { '<Up>', -1 } }) do
      local key, direction = item[1], item[2]
      vim.keymap.set('n', key, function()
        local active = M.state()
        if not M.mobile or not active or active.win ~= api.nvim_get_current_win() then
          api.nvim_feedkeys(api.nvim_replace_termcodes(key, true, false, true), 'n', false); return
        end
        local node, nodes = tree:get_node(), tree:get_nodes()
        if node and nodes[1] and node:get_id() == nodes[1]:get_id() and direction < 0 then
          M.focus_toolbar(); return
        end
        if node and nodes[#nodes] and node:get_id() == nodes[#nodes]:get_id() and direction > 0 then
          M.focus_navigation(); return
        end
        for _ = 1, vim.v.count1 do
          local _, first, last = tree:get_node()
          if not first then return end
          local _, next_first, next_last = tree:get_node(direction > 0 and last + 1 or first - 1)
          if not next_first then return end
          api.nvim_win_set_cursor(state.winid, { math.floor((next_first + next_last) / 2), 0 })
        end
      end, { buffer = state.bufnr, desc = 'Move between file cards' })
    end
  end
  local node, first, last = tree:get_node()
  if tree.agent_mobile_width ~= width
    or (node and (node.type == 'file' or node.type == 'directory') and first and last - first ~= 2) then
    local id = node and node:get_id()
    tree.agent_mobile_width = width
    tree:render()
    local _, first, last = tree:get_node(id)
    if first then api.nvim_win_set_cursor(main.win, { math.floor((first + last) / 2), 0 }) end
  end
  if main.parent_target == state.path then
    local _, start = tree:get_node(main.parent_target)
    if start then
      api.nvim_win_set_cursor(main.win, { start, 0 })
      api.nvim_win_call(main.win, function() vim.cmd('normal! zt') end)
      main.parent_target = nil
    end
  end
  if main.restore_files and main.restore_files.path == state.path then
    local saved = main.restore_files
    if M.restore_files_view(state, saved, true) then main.restore_files = nil end
  end
  M.tree_selection(state)
end
function M.ensure()
  if not M.mobile then return end
  local tab = api.nvim_get_current_tabpage()
  local state = M.states[tab]
  if state and valid(state.win) then
    -- Neo-tree can finish an asynchronous refresh after the user leaves Files.
    if state.kind ~= 'files' and vim.bo[api.nvim_win_get_buf(state.win)].filetype == 'neo-tree' then
      local buf = state.kind == 'terminal' and ui.terminal_buf
        or (state.kind ~= 'editor' and state.patch or state.buf)
      if buf and api.nvim_buf_is_valid(buf) then api.nvim_win_set_buf(state.win, buf) end
    end
    local desired, actual = geometry(state), api.nvim_win_get_config(state.win)
    if desired.width ~= actual.width or desired.height ~= actual.height or desired.row ~= actual.row or desired.col ~= actual.col then
      api.nvim_win_set_config(state.win, desired)
    end
    M.decorate(state)
    if api.nvim_win_get_config(0).relative == '' then stop_input(); api.nvim_set_current_win(state.win) end
    return state
  end
  local review = require('diffview.lib').get_current_view()
  local review_state = review and vim.deepcopy(ui.capture_review())
  if review then ui.back(); tab = api.nvim_get_current_tabpage() end
  local origin = ui.edit_win
  if not valid(origin) or api.nvim_win_get_tabpage(origin) ~= tab or not is_file(api.nvim_win_get_buf(origin)) then
    origin = nil
    for _, win in ipairs(api.nvim_tabpage_list_wins(tab)) do
      if api.nvim_win_get_config(win).relative == '' and is_file(api.nvim_win_get_buf(win)) then origin = win; break end
    end
  end
  if not origin then
    for _, win in ipairs(api.nvim_tabpage_list_wins(tab)) do
      if api.nvim_win_get_config(win).relative == '' then origin = win; break end
    end
  end
  if not origin then return end
  local previous = api.nvim_get_current_win()
  local browser = vim.bo[api.nvim_win_get_buf(previous)].filetype == 'neo-tree'
  local buf = api.nvim_win_get_buf(origin)
  if not is_file(buf) then buf = api.nvim_create_buf(true, false) end
  state = { origin = origin, buf = buf, desktop = M.desktop[tab],
    view = api.nvim_win_call(origin, vim.fn.winsaveview), kind = 'editor', review = review_state, files = M.file_states[tab],
    file_returns = M.file_returns[tab] or {} }
  if browser then
    local tree = require('neo-tree.sources.manager').get_state_for_window(previous)
    if tree and tree.tree then
      local node = tree.tree:get_node()
      local dir = ui.file_directory()
      if node then
        state.files = { path = tree.path, workspace = vim.fs.root(dir, '.git') or dir,
          selected = node:get_id(), view = api.nvim_win_call(previous, vim.fn.winsaveview),
          top = (tree.tree:get_node(vim.fn.line('w0', previous)) or node):get_id() }
      end
    end
  end
  M.states[tab] = state
  M.file_returns[tab] = state.file_returns
  state.win = api.nvim_open_win(state.buf, false, geometry())
  M.decorate(state)
  api.nvim_win_call(state.win, function() vim.fn.winrestview(state.view) end)
  local terminal = vim.bo[api.nvim_win_get_buf(previous)].buftype == 'terminal' and api.nvim_win_get_buf(previous)
  if terminal then
    ui.terminal_buf = terminal
    api.nvim_win_set_buf(state.win, terminal)
    state.kind = 'terminal'
    M.decorate(state)
  end
  if api.nvim_win_get_config(previous).relative == '' then
    stop_input()
    -- An empty mobile buffer has nothing to edit: start on the toolbar so
    -- arrow keys immediately have an explicit owner.
    if M.mobile and state.kind == 'editor' and api.nvim_buf_get_name(state.buf) == '' and valid(state.toolbar) then
      api.nvim_set_current_win(state.toolbar)
    else
      api.nvim_set_current_win(state.win)
    end
  end
  if review_state then M.git(review_state.mode, review_state.revision, review_state.root, review_state.title) end
  if browser then M.files() end
  return state
end
function M.editor()
  local state = M.ensure()
  if not state then return end
  M.remember_files(state)
  stop_input()
  api.nvim_set_current_win(state.win)
  if not is_file(api.nvim_win_get_buf(state.win)) then
    if not state.buf or not is_file(state.buf) then state.buf = api.nvim_create_buf(true, false); state.view = nil end
    api.nvim_win_set_buf(state.win, state.buf)
    if state.view then vim.fn.winrestview(state.view) end
  end
  state.token = nil
  M.remember(state)
  M.decorate(state)
  ui.edit_win = state.win
end
function M.files(directory)
  local state = M.ensure()
  if state.kind == 'files' and not directory then M.editor(); return end
  M.editor()
  local dir = ui.file_directory()
  local workspace = vim.fs.root(dir, '.git') or dir
  if directory then state.files = nil; dir = directory end
  if state.files and state.files.workspace ~= workspace then state.files = nil end
  state.restore_files = state.files
  if state.files and vim.fn.isdirectory(state.files.path) ~= 1 then state.files, state.restore_files = nil, nil end
  require('neo-tree.command').execute({ action = 'focus', source = 'filesystem', position = 'current',
    dir = state.files and state.files.path or dir, reveal = false, reveal_file = state.files and state.files.selected })
  state.kind = 'files'
  M.decorate(state)
end
function M.project_files()
  local state = M.state()
  if not state then return end
  local root = ui.project_root()
  M.files(root)
  state.parent_target = root
  M.decorate(state)
end
function M.terminal_control(action)
  local state = M.state()
  if not state or state.kind ~= 'terminal' or not valid(state.win) then return end
  api.nvim_set_current_win(state.win)
  local buf = api.nvim_win_get_buf(state.win)
  if vim.bo[buf].buftype ~= 'terminal' then return end
  if action == 'interrupt' then
    api.nvim_chan_send(vim.b[buf].terminal_job_id, '\003')
  elseif action == 'paste' then
    api.nvim_paste(vim.fn.getreg('+'), true, -1)
  end
  resume_input(state.win)
end
function M.terminal_interrupt() M.terminal_control('interrupt') end
function M.terminal_paste() M.terminal_control('paste') end
function M.toggle_tools()
  local state = M.state()
  if not state then return end
  state.show_tools = not state.show_tools
  M.decorate(state)
end
function M.parent()
  local main = M.state()
  if not main or main.kind ~= 'files' then return end
  local state = require('neo-tree.sources.manager').get_state_for_window(main.win)
  if state then
    main.parent_target = vim.fs.dirname(state.path)
    api.nvim_set_current_win(main.win)
    require('neo-tree.sources.filesystem.commands').navigate_up(state)
  end
end
function M.terminal()
  local state = M.ensure()
  if vim.bo[api.nvim_win_get_buf(state.win)].buftype == 'terminal' then M.editor(); return end
  M.editor()
  if ui.terminal_buf and api.nvim_buf_is_valid(ui.terminal_buf) then
    api.nvim_set_current_buf(ui.terminal_buf)
  else
    vim.cmd.terminal()
    ui.terminal_buf = api.nvim_get_current_buf()
    vim.bo.bufhidden = 'hide'
  end
  vim.bo.buflisted = false
  state.kind = 'terminal'
  M.decorate(state)
  resume_input(state.win)
end
function M.git(mode, revision, root, title)
  M.editor()
  local state = M.state()
  root = root or ui.project_root()
  if not vim.fs.root(root, '.git') then vim.notify('No Git repository for the current file'); return end
  local saved = state.review
  if not saved or saved.mode ~= mode or saved.root ~= root or saved.revision ~= revision then
    saved = { files = {}, layout = ui.diff_layout }; state.review = saved
  end
  saved.mode, saved.root, saved.revision, saved.title = mode, root, revision, title
  local cmd = { 'git', '-C', root, '-c', 'core.quotepath=false' }
  if mode == 'history' then
    vim.list_extend(cmd, { 'log', '--no-color', '-n', '20', '-p', '--no-ext-diff', '--', api.nvim_buf_get_name(state.buf) })
  else
    vim.list_extend(cmd, { 'diff', '--no-ext-diff', '--no-color' })
    if mode == 'staged' then cmd[#cmd + 1] = '--cached' end
    if revision then cmd[#cmd + 1] = revision; cmd[#cmd + 1] = '--' end
  end
  if not state.patch or not api.nvim_buf_is_valid(state.patch) then
    state.patch = api.nvim_create_buf(false, true)
    vim.bo[state.patch].filetype = 'diff'
  end
  local function contents(lines)
    vim.bo[state.patch].modifiable = true
    api.nvim_buf_set_lines(state.patch, 0, -1, false, lines)
    vim.bo[state.patch].modifiable = false
    vim.bo[state.patch].modified = false
  end
  contents({ 'Loading ' .. mode .. '…' })
  api.nvim_set_current_buf(state.patch)
  state.kind = mode
  state.compare_title = title
  local token = {}; state.token = token
  M.decorate(state)
  vim.system(cmd, { text = true, timeout = 10000 }, vim.schedule_wrap(function(result)
    if not valid(state.win) or state.token ~= token or not api.nvim_buf_is_valid(state.patch) then return end
    local text = result.code == 0 and result.stdout or ('Git ' .. mode .. ' failed (' .. result.code .. ')\n' .. (result.stderr or ''))
    if not text or text == '' then text = 'No ' .. mode .. ' changes' end
    if #text > 500000 then text = text:sub(1, 500000) .. '\nPreview truncated.' end
    contents(vim.split(text, '\n', { plain = true }))
    local saved_view = state.review.inline_active and state.review.inline and state.review.inline.preview or state.review.mobile_view
    if saved_view then
      api.nvim_win_call(state.win, function() vim.fn.winrestview(saved_view) end)
    elseif state.review.commit and state.review.mode == 'history' then
      for row, line in ipairs(api.nvim_buf_get_lines(state.patch, 0, -1, false)) do
        if line == 'commit ' .. state.review.commit then
          api.nvim_win_call(state.win, function() vim.fn.winrestview({ lnum = row, col = 0, topline = row }) end)
          break
        end
      end
    elseif state.review.selected then
      local target = 'b/' .. state.review.selected
      for row, line in ipairs(api.nvim_buf_get_lines(state.patch, 0, -1, false)) do
        if line:match('^diff %-%-git ') and line:find(target, 1, true) then
          api.nvim_win_call(state.win, function() vim.fn.winrestview({ lnum = row, col = 0, topline = row }) end)
          break
        end
      end
    end
  end))
end
function M.picker_options(title)
  if not M.mobile then return {} end
  return { previewer = false, layout_strategy = 'vertical', prompt_title = title,
    layout_config = { width = 0.98, height = function(_, _, lines) return math.max(5, lines - 4) end,
      anchor = 'S', prompt_position = 'top', mirror = true }, border = true }
end
function M.path_menu()
  M.actions({ { label = 'Copy full path', action = ui.copy_full_path },
    { label = 'Copy relative path', action = ui.copy_relative_path } }, 'Copy path', M.menu)
end
function M.menu(section)
  local state, entries = M.state(), {}
  if not state then return end
  section = section or 'file'
  api.nvim_set_current_win(state.win)
  local function add(label, action) entries[#entries + 1] = { label = label, action = action } end
  local function commands(items, title)
    local result = {}
    for _, item in ipairs(items) do result[#result + 1] = { label = item[1], action = ui[item[2]] } end
    M.actions(result, title, function() M.menu(section) end)
  end
  local title
  if section == 'general' then
    title = 'General actions'
    if state.kind ~= 'editor' and state.kind ~= 'files' and M.chrome(state).navigation == 0 then add('Editor', ui.editor) end
    add('Open files (' .. M.file_count() .. ')', function() M.buffers(function() M.menu('general') end) end)
    add('Changes · editor', ui.diff)
    add('Review scope', ui.change_mode)
    if ui.browser_review_available() then add('Review · web', ui.browser_review) end
    if ui.review_notes_available() then
      add('Add note', ui.review_note)
      add(ui.review_notes_label(), ui.review_notes)
      add('Send notes', ui.review_send)
    end
    if require('browser_review').provider() == 'plannotator' then add('Inbox · web', ui.review_inbox) end
    add('Find file', ui.find)
    add('Files', ui.files)
    add('Search project', ui.search)
    if state.kind ~= 'terminal' then add('Terminal', ui.terminal) end
    add('Git', function() commands({ { 'Changes', 'diff' }, { 'Staged changes', 'staged' }, { 'Compare branches', 'compare_branches' }, { 'Commits', 'commits' }, { 'File history', 'history' },
      { 'Preview hunk', 'preview' }, { 'Previous change', 'prev_change' }, { 'Next change', 'next_change' },
      { 'Stage hunk at editor cursor', 'stage' }, { 'Blame line', 'blame' } }, 'Git') end)
    add('Layout', M.layout_menu)
    if state.kind == 'editor' and (state.show_tools or vim.o.lines - vim.o.cmdheight - 1 >= M.tabs_height() + 7) then
      add(state.show_tools and 'Hide toolbar' or 'Show toolbar', M.toggle_tools)
    end
    add('Usage', function() commands({ { 'Codex usage', 'codex_usage' }, { 'Claude usage', 'claude_usage' } }, 'Usage') end)
  elseif state.kind == 'files' then
    local tree = require('neo-tree.sources.manager').get_state_for_window(state.win)
    local node = tree and tree.tree and tree.tree:get_node(api.nvim_win_get_cursor(state.win)[1])
    title = 'File: ' .. (node and node.name or 'selection')
    add('Copy full path', ui.copy_full_path)
    add('Copy relative path', ui.copy_relative_path)
    for _, item in ipairs({ { 'New file in folder', 'a' }, { 'New folder', 'A' }, { 'Rename', 'r' },
      { 'Delete', 'd' }, { 'Refresh', 'R' } }) do
      local key = item[2]; add(item[1], function() ui.tree_action(key, state.win) end)
    end
    if M.chrome(state).navigation == 0 then add('Parent folder', M.parent) end
    add('Project root', M.project_files)
    add('Clipboard', function()
      local items = {}
      for _, item in ipairs({ { 'Copy', 'y' }, { 'Cut', 'x' }, { 'Paste', 'p' } }) do
        local key = item[2]; items[#items + 1] = { label = item[1], action = function() ui.tree_action(key, state.win) end }
      end
      M.actions(items, 'File clipboard', M.menu)
    end)
  elseif state.kind == 'terminal' then
    title = 'Terminal actions'
    add('Ctrl-C: Stop command', function() M.terminal_control('interrupt') end)
    add('Paste', function() M.terminal_control('paste') end)
  else
    title = 'File: ' .. (vim.fn.fnamemodify(api.nvim_buf_get_name(state.buf), ':t'))
    if state.kind == 'editor' and vim.bo[state.buf].modifiable then add('Save', ui.save) end
    add('Copy full path', ui.copy_full_path)
    add('Copy relative path', ui.copy_relative_path)
    if #ui.closed_files > 0 then add('Reopen closed file', ui.reopen_closed) end
    local pdf = vim.b[state.buf].media_pdf
    if state.kind == 'editor' and pdf then
      add(('PDF: Previous page (%d/%d)'):format(pdf.page, pdf.pages), function() AgentMedia.previous(state.win) end)
      add(('PDF: Next page (%d/%d)'):format(pdf.page, pdf.pages), function() AgentMedia.next(state.win) end)
    elseif state.kind == 'editor' and vim.bo[state.buf].filetype == 'markdown' then add('Markdown: Preview / Source', function() AgentMedia.markdown(state.win) end) end
    if state.kind == 'editor' and vim.bo[state.buf].modifiable then
      add('Save as', ui.save_as)
      add('New file', ui.new_file)
    end
    add('Close file', ui.close)
  end
  local popup = M.actions(entries, title, nil, false, section)
  return popup
end
function M.file_count()
  local count = 0
  for _, buf in ipairs(api.nvim_list_bufs()) do if vim.bo[buf].buflisted and is_file(buf) then count = count + 1 end end
  return count
end
function M.draw_menu_header()
  local popup = M.popup
  if not popup or (popup.picker and popup.picker.closed) or not valid(popup.header_win) then return end
  local list, controls = popup.picker.list, {}
  if popup.layout_menu then
    local width = api.nvim_win_get_width(popup.header_win)
    local text = width < 24 and (M.mobile and 'Mobile' or 'Desktop') or ('Layout · ' .. (M.mobile and 'Mobile' or 'Desktop'))
    local line = text .. string.rep(' ', math.max(0, width - #text - 5)) .. '[ × ]'
    local buf = api.nvim_win_get_buf(popup.header_win)
    if popup.drawn_win ~= popup.header_win or not popup.header_lines or popup.header_lines[1] ~= line then
      vim.bo[buf].modifiable = true
      api.nvim_buf_set_lines(buf, 0, -1, false, { line })
      vim.bo[buf].modifiable = false
      vim.bo[buf].modified = false
      popup.drawn_win, popup.header_lines = popup.header_win, { line }
    end
    popup.controls = { { key = 'dismiss', first = width - 4, last = width } }
    return
  end
  local width = api.nvim_win_get_width(popup.header_win)
  if popup.back then controls[#controls + 1] = { key = 'menu_back', label = width < 22 and '‹' or 'Back' } end
  if popup.section then
    local context = M.state() and M.state().kind == 'terminal' and (width >= 34 and 'Terminal' or 'Term') or 'File'
    controls[#controls + 1] = { key = 'section_file', label = width < 17 and 'F' or context }
    controls[#controls + 1] = { key = 'section_general', label = width < 20 and 'A' or (width < 34 and 'App' or 'General') }
  end
  if list:count() > list:height() then
    local page_size = math.max(popup.card_height, math.floor(list:height() / popup.card_height) * popup.card_height)
    local page, pages = math.floor((list.top - 1) / page_size) + 1, math.ceil(list:count() / page_size)
    local label = (width < 34 and '%d/%d' or 'Next %d/%d'):format(page, pages)
    controls[#controls + 1] = { key = 'menu_next', label = width < 17 and '›' or label }
  end
  controls[#controls + 1] = { key = 'dismiss', label = width < 20 and '×' or 'Close' }
  local lines = draw_buttons(controls, width)
  -- The section name lives in the border, leaving three full rows for controls.
  local title = M.short_name(popup.title, math.max(1, api.nvim_win_get_width(popup.header_win) - 4))
  lines[1] = '┌ ' .. title .. ' ' .. string.rep('─', math.max(0, api.nvim_win_get_width(popup.header_win) - vim.fn.strdisplaywidth(title) - 4)) .. '┐'
  if popup.drawn_win ~= popup.header_win or not vim.deep_equal(popup.header_lines, lines) then
    local buf = api.nvim_win_get_buf(popup.header_win)
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    vim.bo[buf].modified = false
    popup.drawn_win, popup.header_lines = popup.header_win, lines
  end
  if popup.section then
    local buf = api.nvim_win_get_buf(popup.header_win)
    api.nvim_buf_clear_namespace(buf, toolbar_ns, 0, -1)
    local label = popup.section == 'file' and controls[1].label or controls[2].label
    local first = lines[2]:find(label, 1, true)
    if first then api.nvim_buf_set_extmark(buf, toolbar_ns, 1, first - 1, { end_col = first - 1 + #label, hl_group = 'AgentActivityActive' }) end
  end
  popup.controls = controls
end
function M.menu_control_click(column, line)
  local popup = M.popup
  if not popup or (popup.layout_menu and line ~= 1) or (not popup.layout_menu and (line < 1 or line > popup.header_height)) then return end
  for _, control in ipairs(popup.controls or {}) do
    local row = control.row or 1
    if line >= row and line < row + 3 and column >= control.first and column <= control.last then M[control.key](); return end
  end
end
function M.section_file() M.menu('file') end
function M.section_general() M.menu('general') end
function M.dismiss(restore_input)
  local popup = M.popup
  if not popup then return end
  if popup.panel then M.panel_close(popup, false, restore_input ~= false); return end
  popup.restore_input = restore_input ~= false
  popup.picker:close()
end
function M.menu_back()
  local back = M.popup and M.popup.back
  M.dismiss(false)
  if back then back() end
end
function M.menu_next()
  local popup = M.popup
  if not popup then return end
  if popup.panel then
    local count = #popup.entries * popup.card_height
    if count <= popup.rows_visible then return end
    popup.top = popup.top + popup.rows_visible
    if popup.top > count then popup.top = 1 end
    popup.selected = math.floor((popup.top - 1) / popup.card_height) + 1
    M.panel_render(M.state())
    M.draw_menu_header()
    return
  end
  local list = popup.picker.list
  local next_item = list.top + list:height()
  if next_item > list:count() then next_item = 1 end
  list:view(next_item, next_item)
  M.draw_menu_header()
end
function M.layout_card_height()
  return math.max(1, math.min(3, math.floor((vim.o.lines - vim.o.cmdheight - 2) / 3)))
end
local function panel_window(state, key, row, height, focusable)
  local win = state[key]
  local config = { relative = 'editor', row = row, col = 0, width = vim.o.columns, height = height,
    border = 'none', style = 'minimal', focusable = focusable, mouse = true, zindex = 60 }
  if not valid(win) then
    local buf = api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = 'wipe'
    vim.bo[buf].filetype = key == 'panel_header' and 'agent-mobile-panel-header' or 'agent-mobile-panel'
    win = api.nvim_open_win(buf, false, config)
    state[key] = win
    vim.w[win].agent_mobile_menu = true
    vim.w[win].agent_mobile_panel = true
    for option, value in pairs({ winbar = '', wrap = false, number = false, relativenumber = false,
      signcolumn = 'no', foldcolumn = '0', statuscolumn = '', cursorline = false,
      winhighlight = key == 'panel_header' and 'Normal:AgentActivity,NormalNC:AgentActivity'
        or 'Normal:Normal,NormalNC:Normal' }) do
      vim.wo[win][option] = value
    end
  else
    local actual = api.nvim_win_get_config(win)
    if actual.width ~= config.width or actual.row ~= config.row or actual.height ~= config.height then
      api.nvim_win_set_config(win, config)
    end
  end
  return win
end
function M.panel(state)
  local data = state and state.panel_data
  if not data then
    if state and valid(state.panel_header) then pcall(api.nvim_win_close, state.panel_header, true) end
    if state and valid(state.panel_list) then pcall(api.nvim_win_close, state.panel_list, true) end
    if state then state.panel_header, state.panel_list = nil, nil end
    return
  end
  local chrome = M.chrome(state)
  if (data.panel_height or 0) <= 0 then return end
  local row = chrome.top + chrome.height
  local header = panel_window(state, 'panel_header', row, data.header_height, false)
  local list = panel_window(state, 'panel_list', row + data.header_height, data.rows_visible, true)
  data.header_win, data.win = header, list
  local list_buf = api.nvim_win_get_buf(list)
  if not vim.b[list_buf].agent_mobile_panel_keys then
    vim.b[list_buf].agent_mobile_panel_keys = true
    for _, item in ipairs({ { '<Down>', 1 }, { 'j', 1 }, { '<Up>', -1 }, { 'k', -1 } }) do
      local key, delta = item[1], item[2]
      vim.keymap.set('n', key, function() M.panel_move(delta) end,
        { buffer = list_buf, desc = 'Move between panel actions' })
    end
    vim.keymap.set('n', '<Left>', M.focus_toolbar, { buffer = list_buf, desc = 'Focus the toolbar' })
    vim.keymap.set('n', '<Right>', M.focus_toolbar, { buffer = list_buf, desc = 'Focus the toolbar' })
    vim.keymap.set('n', '<CR>', M.panel_activate, { buffer = list_buf, desc = 'Run the selected action' })
    vim.keymap.set('n', '<Esc>', function() M.dismiss() end, { buffer = list_buf, desc = 'Close the action panel' })
    local function mouse()
      local pos = vim.fn.getmousepos()
      local current = M.popup
      if not current or not current.panel or pos.winid ~= list or pos.line == 0 then
        return ui.mouse('left', false)
      end
      M.ignore_release = true
      return '<Cmd>lua AgentLayout.select_menu(' .. (pos.line + current.top - 1) .. ')<CR>'
    end
    for _, key in ipairs({ '<LeftMouse>', '<2-LeftMouse>', '<3-LeftMouse>', '<4-LeftMouse>' }) do
      vim.keymap.set('n', key, mouse, { buffer = list_buf, expr = true })
    end
  end
  local list_stub = {
    win = { win = list }, top = data.top,
    count = function() return #data.entries * data.card_height end,
    height = function() return data.rows_visible end,
    idx2row = function(_, index) return index - (data.top - 1) end,
    row2idx = function(_, list_row) return list_row + (data.top - 1) end,
    get = function(_, index) return index >= 1 and index <= #data.entries * data.card_height end,
    view = function(_, first) data.top = math.max(1, first or 1); M.panel_render(M.state()) end,
    move = function(_, delta) M.panel_move(delta > 0 and 1 or -1) end,
  }
  data.picker = data.picker or {}
  data.picker.list = list_stub
  data.picker.closed, data.picker.shown = false, true
  data.picker.input = { win = { valid = function() return false end } }
  data.picker.preview = { win = { valid = function() return false end } }
  data.picker.layout = { root = { win = header } }
  data.picker.action = function(_, name) if name == 'confirm' then M.panel_activate() end end
  M.draw_menu_header()
  M.panel_render(state)
end
function M.panel_render(state)
  local data = M.popup
  state = state or M.state()
  if not data or not data.panel or not valid(data.win) or not state or state.panel_data ~= data then return end
  local width = api.nvim_win_get_width(data.win)
  local count = #data.entries * data.card_height
  local visible = math.max(data.card_height, data.rows_visible or data.card_height)
  local first = (data.selected - 1) * data.card_height + 1
  if first < data.top then data.top = first end
  if first + data.card_height - 1 > data.top + visible - 1 then
    data.top = first + data.card_height - visible
  end
  data.top = math.max(1, data.top)
  if data.card_height > 1 then data.top = math.floor((data.top - 1) / data.card_height) * data.card_height + 1 end
  data.top = math.min(data.top, math.max(1, count - visible + 1))
  local lines = {}
  for row = 1, visible do
    local index = data.top + row - 1
    if index <= count then
      local entry = data.entries[math.ceil(index / data.card_height)]
      local part = data.card_height == 1 and 2 or 3 - data.card_height + ((index - 1) % data.card_height + 1)
      lines[#lines + 1] = M.button_lines(entry.label, width, entry.icon, false, 'left')[part]
    else
      lines[#lines + 1] = string.rep(' ', width)
    end
  end
  local buf = api.nvim_win_get_buf(data.win)
  if not vim.deep_equal(api.nvim_buf_get_lines(buf, 0, -1, false), lines) then
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    vim.bo[buf].modified = false
  end
  api.nvim_buf_clear_namespace(buf, panel_ns, 0, -1)
  local selected_row = first - (data.top - 1)
  if selected_row >= 1 and selected_row <= visible then
    for row = selected_row, math.min(visible, selected_row + data.card_height - 1) do
      api.nvim_buf_set_extmark(buf, panel_ns, row - 1, 0,
        { line_hl_group = 'AgentActionPanelSelection', priority = 200 })
    end
  end
  local cursor = selected_row + math.floor((data.card_height - 1) / 2)
  if cursor >= 1 and cursor <= visible then pcall(api.nvim_win_set_cursor, data.win, { cursor, 0 }) end
  data.picker.list.top = data.top
end
function M.panel_move(delta)
  local data = M.popup
  if not data or not data.panel then return end
  data.selected = math.max(1, math.min(#data.entries, (data.selected or 1) + delta))
  M.panel_render(M.state())
end
function M.panel_activate()
  local data = M.popup
  if not data or not data.panel or not data.selected then return end
  M.select_menu((data.selected - 1) * data.card_height + 1)
end
function M.focus_panel()
  local data = M.popup
  if data and data.panel and valid(data.win) then api.nvim_set_current_win(data.win) end
end
function M.panel_close(popup, confirmed, restore)
  if not popup or not popup.panel then return end
  local state = M.state()
  if state and state.panel_data == popup then state.panel_data = nil end
  if M.popup == popup then M.popup = nil end
  if valid(popup.header_win) then pcall(api.nvim_win_close, popup.header_win, true) end
  if valid(popup.win) then pcall(api.nvim_win_close, popup.win, true) end
  if state then state.panel_header, state.panel_list = nil, nil end
  local origin = popup.origin
  popup.restore_input = restore ~= false
  if popup.on_close then pcall(popup.on_close, confirmed == true or popup.confirmed == true) end
  vim.schedule(function()
    if restore ~= false and valid(origin) and api.nvim_win_get_tabpage(origin) == api.nvim_get_current_tabpage() then
      pcall(api.nvim_set_current_win, origin)
    end
    if popup.restore_input ~= false and popup.terminal and valid(origin)
      and api.nvim_get_current_win() == origin then resume_input(origin) end
    if state and M.states[api.nvim_get_current_tabpage()] == state then M.decorate(state) end
    M.update()
  end)
end
local snacks_actions
function M.panel_actions(entries, title, back, layout_menu, section, on_close)
  local state = M.state()
  if not state or not valid(state.win) then
    return snacks_actions(entries, title, back, layout_menu, section, on_close)
  end
  M.dismiss(false)
  stop_input()
  local header_height = layout_menu and 1 or 3
  local card_height = layout_menu and M.layout_card_height()
    or math.max(1, math.min(3, vim.o.lines - vim.o.cmdheight - 1 - header_height))
  local items = {}
  for _, entry in ipairs(entries) do
    items[#items + 1] = { label = entry.label, action = entry.action,
      icon = entry.icon or (title and title:match('^Open files') and icons.File) or M.icon(entry.label) }
  end
  if #items == 0 then items[1] = { label = 'No open files', icon = icons.File, action = function() end } end
  local popup = { panel = true, title = title, entries = items, back = back, origin = api.nvim_get_current_win(),
    terminal = vim.bo.buftype == 'terminal', layout_menu = layout_menu, section = section,
    header_height = header_height, card_height = card_height,
    base_header_height = header_height, base_card_height = card_height,
    top = 1, selected = 1, rows_visible = card_height, on_close = on_close }
  state.panel_data, M.popup = popup, popup
  M.decorate(state)
  M.focus_panel()
  return popup
end
snacks_actions = function(entries, title, back, layout_menu, section, on_close)
  M.dismiss(false)
  local popup = { title = title, entries = entries, back = back, origin = api.nvim_get_current_win(), terminal = vim.bo.buftype == 'terminal', layout_menu = layout_menu, section = section }
  stop_input()
  local header_height = layout_menu and 1 or 3
  local card_height = layout_menu and M.layout_card_height()
    or math.max(1, math.min(3, vim.o.lines - vim.o.cmdheight - 1 - header_height))
  popup.card_height = card_height
  popup.header_height = header_height
  local items, keys = {}, {}
  for index, entry in ipairs(entries) do
    for row = 1, card_height do
      local part = card_height == 1 and 2 or 3 - card_height + row
      items[#items + 1] = { text = entry.label, icon = entry.icon
        or (title:match('^Open files') and icons.File) or M.icon(entry.label), menu_index = index, part = part }
    end
  end
  if #items == 0 then for part = 1, 3 do items[#items + 1] = { text = 'No open files', part = part } end end
  local function mouse()
    local picker = popup.picker
    local pos = vim.fn.getmousepos()
    if pos.winid ~= picker.list.win.win or pos.line == 0 then return ui.mouse('left', false) end
    M.ignore_release = true
    return '<Cmd>lua AgentLayout.select_menu(' .. picker.list:row2idx(pos.line) .. ')<CR>'
  end
  for _, key in ipairs({ '<LeftMouse>', '<2-LeftMouse>', '<3-LeftMouse>', '<4-LeftMouse>' }) do
    keys[key] = { mouse, expr = true }
  end
  keys['j'] = function() popup.picker.list:move(card_height) end
  keys['k'] = function() popup.picker.list:move(-card_height) end
  keys['<Down>'], keys['<Up>'] = keys.j, keys.k
  keys['<Left>'] = function() M.focus_cycle(-1) end
  keys['<Right>'] = function() M.focus_cycle(1) end
  popup.picker = Snacks.picker({ title = title, items = items, focus = 'list', main = { current = true },
    icons = { ui = { selected = '', unselected = '' } },
    formatters = { selected = { show_always = true, unselected = false } },
    format = function(item, picker)
      local selected = picker.list and picker.list.cursor
      local start = (item.menu_index - 1) * card_height + 1
      local hl = selected and selected >= start and selected < start + card_height and 'Visual' or nil
      local line = M.button_lines(item.text, api.nvim_win_get_width(picker.list.win.win), item.icon, false, 'left')[item.part]
      return { { line, hl } }
    end,
    sort = { fields = { 'idx' } },
    layout = { hidden = { 'input', 'preview' }, layout = {
      box = 'vertical', width = layout_menu and math.min(vim.o.columns, 40) or 0,
      max_width = layout_menu and 40 or 64, min_width = math.min(48, vim.o.columns),
      row = layout_menu and math.max(0, vim.o.lines - vim.o.cmdheight - 1 - header_height - #items) or 0,
      col = layout_menu and math.max(0, vim.o.columns - 40) or nil, border = 'none',
      height = function() return header_height + math.min(#items, math.max(card_height,
        math.floor((vim.o.lines - vim.o.cmdheight - 1 - header_height) / card_height) * card_height)) end,
      backdrop = false, zindex = 80, w = { agent_mobile_menu = true },
      wo = { winbar = '' }, { box = 'vertical', height = header_height }, { win = 'list', border = 'none' },
    } },
    win = { list = { keys = keys, w = { agent_mobile_menu = true }, wo = { wrap = false, scrolloff = 0 } } },
    confirm = function(_, item)
      local entry = item and entries[item.menu_index]
      if not entry then return end
      popup.confirmed = true
      M.dismiss(false)
      vim.schedule(function()
        entry.action()
        vim.schedule(function()
          if vim.bo.buftype == 'prompt' then resume_input(api.nvim_get_current_win()) end
        end)
      end)
    end,
    on_show = function(picker)
      popup.picker = picker
      M.popup = popup
      popup.win, popup.header_win = picker.list.win.win, picker.layout.root.win
      api.nvim_win_set_config(popup.header_win, { mouse = true })
      M.draw_menu_header()
    end,
    on_close = function()
      if on_close then on_close(popup.confirmed == true) end
      if M.popup ~= popup then return end
      M.popup = nil
      vim.schedule(function()
        if popup.restore_input ~= false and popup.terminal and valid(popup.origin) and api.nvim_get_current_win() == popup.origin then resume_input(popup.origin) end
        M.update()
      end)
    end,
  })
  -- The picker cursorline covers one line; menu cards span several. Render
  -- the selected card ourselves and suppress the single-line cursorline.
  if popup.picker and popup.picker.list then
    local update = popup.picker.list.update_cursorline
    popup.picker.list.update_cursorline = function(self)
      update(self)
      if self.win and self.win:win_valid() then
        pcall(api.nvim_set_option_value, 'cursorline', false, { win = self.win.win })
      end
    end
    popup.picker.list:update_cursorline()
    -- Center the cursor inside the first card instead of leaving it on the
    -- card's top border, which looked like a different item was selected.
    popup.picker.list:move(math.floor(card_height / 2) + 1, true)
  end
  return popup
end
-- Mobile uses a real bottom panel so the layout stays visible and edits keep
-- their ordinary arrows; the desktop picker remains its compact submenu.
function M.actions(entries, title, back, layout_menu, section, on_close)
  if not M.mobile or not M.state() then
    return snacks_actions(entries, title, back, layout_menu, section, on_close)
  end
  return M.panel_actions(entries, title, back, layout_menu, section, on_close)
end
function M.select_menu(index)
  local popup = M.popup
  if not popup then return end
  if popup.panel then
    local entry = popup.entries[math.floor((index - 1) / popup.card_height) + 1]
    if not entry then return end
    popup.selected = math.floor((index - 1) / popup.card_height) + 1
    popup.confirmed = true
    M.panel_close(popup, true, false)
    vim.schedule(function()
      entry.action()
      vim.schedule(function()
        if vim.bo.buftype == 'prompt' then resume_input(api.nvim_get_current_win()) end
      end)
    end)
    return
  end
  if not popup.picker.list:get(index) then return end
  popup.picker.list:move(index, true, true)
  popup.picker:action('confirm')
end
function M.buffers(back)
  local entries = {}
  local state = M.state()
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if vim.bo[buf].buflisted and is_file(buf) then
      local name = api.nvim_buf_get_name(buf)
      entries[#entries + 1] = { label = (state and buf == state.buf and '• ' or '')
        .. (name == '' and 'Untitled' or (vim.fs.relpath(ui.project_root(), name) or vim.fn.fnamemodify(name, ':~')))
        .. (vim.bo[buf].modified and ' ●' or ''), action = function() ui.buffer(buf) end }
    end
  end
  M.actions(entries, 'Open files (' .. #entries .. ')', back)
end
function M.short_name(text, width)
  if vim.fn.strdisplaywidth(text) <= width then return text end
  if width <= 1 then return '…' end
  local left, right = '', ''
  local chars = vim.fn.strchars(text)
  local tail = math.ceil((width - 1) / 2)
  while chars > 0 do
    local char = vim.fn.strcharpart(text, chars - 1, 1)
    if vim.fn.strdisplaywidth(char .. right) > tail then break end
    right, chars = char .. right, chars - 1
  end
  for index = 0, chars - 1 do
    local char = vim.fn.strcharpart(text, index, 1)
    if vim.fn.strdisplaywidth(left .. char .. '…' .. right) > width then break end
    left = left .. char
  end
  return left .. '…' .. right
end
function M.button_lines(text, width, icon, icon_on_top, align)
  local inner = math.max(1, width - 2)
  if icon and not icon_on_top and vim.fn.strdisplaywidth(icon .. ' ' .. text) <= inner then text, icon = icon .. ' ' .. text, nil end
  if vim.fn.strdisplaywidth(text) > inner then
    while vim.fn.strdisplaywidth(text) > inner - 1 do text = vim.fn.strcharpart(text, 0, vim.fn.strchars(text) - 1) end
    text = text .. '…'
  end
  local padding = inner - vim.fn.strdisplaywidth(text)
  local top = string.rep('─', inner)
  if icon and vim.fn.strdisplaywidth(icon) <= inner then
    local space = inner - vim.fn.strdisplaywidth(icon)
    top = string.rep('─', math.floor(space / 2)) .. icon .. string.rep('─', math.ceil(space / 2))
  end
  local left, right
  if align == 'left' then
    left, right = 1, math.max(0, padding - 1)
  else
    left, right = math.floor(padding / 2), math.ceil(padding / 2)
  end
  return { '┌' .. top .. '┐',
    '│' .. string.rep(' ', left) .. text .. string.rep(' ', right) .. '│',
    '└' .. string.rep('─', inner) .. '┘' }
end
draw_buttons = function(controls, width)
  local required, icons_width, minimum = 0, 0, {}
  for index, control in ipairs(controls) do
    minimum[index] = math.max(vim.fn.strdisplaywidth(control.label) + 2, control.min_width or 0)
    required = required + minimum[index]
    local icon = M.icon(control.label)
    if icon then icons_width = icons_width + vim.fn.strdisplaywidth(icon) + 1 end
  end
  local icon_on_top = required + icons_width > width
  if not icon_on_top then
    for index, control in ipairs(controls) do
      local icon = M.icon(control.label)
      if icon then minimum[index] = minimum[index] + vim.fn.strdisplaywidth(icon) + 1 end
    end
    required = required + icons_width
  end
  local lines, first = { '', '', '' }, 1
  for index, control in ipairs(controls) do
    local size = required <= width and minimum[index] + math.floor((width - required) / #controls)
      or math.floor(width / #controls)
    if index == #controls then size = width - first + 1 end
    control.first, control.last = first, first + size - 1
    local card = M.button_lines(control.label, size, M.icon(control.label), icon_on_top)
    for row = 1, 3 do lines[row] = lines[row] .. card[row] end
    first = first + size
  end
  return lines
end
local focus_ns = api.nvim_create_namespace('AgentKeyboardFocus')
function M.focus_draw(state, kind)
  local info = state.focus_windows and state.focus_windows[kind]
  if not info or not valid(info.win) then return end
  local buf = api.nvim_win_get_buf(info.win)
  api.nvim_buf_clear_namespace(buf, focus_ns, 0, -1)
  if api.nvim_get_current_win() ~= info.win or #info.controls == 0 then return end
  local index = math.max(1, math.min(state.chrome_focus and state.chrome_focus[kind] or 1, #info.controls))
  state.chrome_focus = state.chrome_focus or {}
  state.chrome_focus[kind] = index
  local control = info.controls[index]
  if not control or not control.first then return end
  for row = 0, 2 do
    local line = api.nvim_buf_get_lines(buf, info.row_start + row, info.row_start + row + 1, false)[1] or ''
    local first = #vim.fn.strcharpart(line, 0, control.first - 1)
    local last = #vim.fn.strcharpart(line, 0, control.last)
    api.nvim_buf_set_extmark(buf, focus_ns, info.row_start + row, first,
      { end_col = last, hl_group = 'AgentKeyboardFocus', priority = 300 })
  end
end
function M.refresh_focus()
  local state = M.state()
  if not state or not state.focus_windows then return end
  for kind in pairs(state.focus_windows) do M.focus_draw(state, kind) end
end
function M.focus_targets()
  local state = M.state()
  if not state then return {} end
  local targets = {}
  local function add(win) if valid(win) then targets[#targets + 1] = win end end
  if M.popup and M.popup.panel then add(M.popup.win)
  elseif M.popup and M.popup.picker and M.popup.picker.list then add(M.popup.picker.list.win.win) end
  add(state.toolbar)
  add(state.tabs)
  add(state.navigation)
  add(state.status)
  add(state.win)
  return targets
end
function M.focus_cycle(delta)
  local targets = M.focus_targets()
  if #targets == 0 then return end
  local current = api.nvim_get_current_win()
  local index
  for i, win in ipairs(targets) do if win == current then index = i; break end end
  index = index and ((index - 1 + delta) % #targets + 1) or (delta > 0 and 1 or #targets)
  api.nvim_set_current_win(targets[index])
  M.refresh_focus()
end
function M.focus_toolbar()
  local state = M.state()
  if not state then return end
  local target = valid(state.toolbar) and state.toolbar
    or (valid(state.navigation) and state.navigation)
    or (valid(state.status) and state.status)
    or state.win
  if valid(target) then api.nvim_set_current_win(target) end
end
function M.focus_navigation()
  local state = M.state()
  local target = state and (valid(state.navigation) and state.navigation or state.status)
  if valid(target) then api.nvim_set_current_win(target) end
end
function M.focus_move(state, kind, delta)
  local info = state.focus_windows and state.focus_windows[kind]
  if not info or #info.controls == 0 then return end
  local index = state.chrome_focus and state.chrome_focus[kind] or 1
  state.chrome_focus = state.chrome_focus or {}
  state.chrome_focus[kind] = (index - 1 + delta) % #info.controls + 1
  M.focus_draw(state, kind)
end
function M.focus_activate(state, kind)
  local info = state.focus_windows and state.focus_windows[kind]
  if not info or #info.controls == 0 then return end
  local index = state.chrome_focus and state.chrome_focus[kind] or 1
  local control = info.controls[index]
  if control then info.activate(control) end
end
local function bind_focus(state, kind, win, controls, activate, row_start)
  state.focus_windows = state.focus_windows or {}
  state.focus_bound = state.focus_bound or {}
  state.focus_windows[kind] = { win = win, controls = controls, activate = activate, row_start = row_start or 0 }
  local buf = api.nvim_win_get_buf(win)
  local function move(delta)
    -- With the panel open, the toolbar edge hands focus back to the panel.
    if kind == 'toolbar' and M.popup and M.popup.panel then
      local info = state.focus_windows.toolbar
      local total = info and #info.controls or #controls
      local index = state.chrome_focus and state.chrome_focus.toolbar or 1
      if (delta < 0 and index <= 1) or (delta > 0 and index >= total) then
        M.focus_panel(); return
      end
    end
    M.focus_move(state, kind, delta)
  end
  if state.focus_bound[kind] ~= buf then
    state.focus_bound[kind] = buf
    vim.keymap.set('n', '<Left>', function() move(-1) end, { buffer = buf, desc = 'Previous control' })
    vim.keymap.set('n', '<Right>', function() move(1) end, { buffer = buf, desc = 'Next control' })
    vim.keymap.set('n', 'h', function() move(-1) end, { buffer = buf, desc = 'Previous control' })
    vim.keymap.set('n', 'l', function() move(1) end, { buffer = buf, desc = 'Next control' })
    vim.keymap.set('n', '<CR>', function() M.focus_activate(state, kind) end, { buffer = buf, desc = 'Activate control' })
    vim.keymap.set('n', '<Up>', function() M.focus_cycle(-1) end, { buffer = buf, desc = 'Previous interface element' })
    vim.keymap.set('n', '<Down>', function() M.focus_cycle(1) end, { buffer = buf, desc = 'Next interface element' })
  end
  M.focus_draw(state, kind)
end
function M.tabs(state)
  local chrome = M.chrome(state)
  if chrome.tabs == 0 then
    if valid(state.tabs) then api.nvim_win_close(state.tabs, true) end
    state.tabs, state.tab_controls = nil, {}
    return
  end
  local buffers, active_index = {}, 1
  local names = {}
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if vim.bo[buf].buflisted and is_file(buf) then
      buffers[#buffers + 1] = buf
      local name = vim.fn.fnamemodify(api.nvim_buf_get_name(buf), ':t')
      names[name] = (names[name] or 0) + 1
      if buf == state.buf then active_index = #buffers end
    end
  end
  local width, height = vim.o.columns, chrome.tabs
  local compact = chrome.compact and chrome.toolbar == 0 and state.kind == 'editor'
  local more_width = compact and width >= 24 and 8 or 0
  local nav = width < 20 and 3 or 4
  local paged = not compact and #buffers > math.max(1, math.floor(width / 20))
  local capacity = compact and 1 or math.max(1, math.floor((width - (paged and 2 * nav or 0)) / 20))
  local first = math.max(1, math.min(state.tabs_first or 1, #buffers - capacity + 1))
  if state.tabs_current ~= state.buf or state.tabs_width ~= width or not state.tabs_first then
    if active_index < first then first = active_index end
    if active_index >= first + capacity then first = active_index - capacity + 1 end
  end
  if compact then first = active_index end
  state.tabs_first, state.tabs_capacity, state.tabs_current, state.tabs_width = first, capacity, state.buf, width
  local controls, lines, column = {}, { '', '', '' }, 1
  local function add(label, size, control)
    local card = M.button_lines(label, size, control.menu and icons.More)
    control.first, control.last, control.ranges = column, column + size - 1, {}
    for row = 1, 3 do
      control.ranges[row] = { #lines[row], #lines[row] + #card[row] }
      lines[row] = lines[row] .. card[row]
    end
    controls[#controls + 1], column = control, column + size
  end
  if paged then add('‹', nav, { step = -1, disabled = first == 1 }) end
  local count = math.min(capacity, #buffers)
  local available = width - (paged and 2 * nav or 0) - more_width
  for index = first, first + count - 1 do
    local buf = buffers[index]
    local size = index == first + count - 1 and width - column + 1 - (paged and nav or 0) - more_width or math.floor(available / count)
    local close = math.min(6, math.max(4, math.floor(size / 3)))
    local name = vim.fn.fnamemodify(api.nvim_buf_get_name(buf), ':t')
    if names[name] > 1 and name ~= '' then name = vim.fn.fnamemodify(api.nvim_buf_get_name(buf), ':h:t') .. '/' .. name end
    if name == '' then name = 'Untitled' end
    local prefix = vim.bo[buf].modified and '● ' or ''
    local suffix = compact and (' ▾ ' .. #buffers) or (require('file_preview').current() == buf and ' ◦' or '')
    local budget = size - close - 2 - vim.fn.strdisplaywidth(prefix .. suffix)
    name = prefix .. M.short_name(name, math.max(1, budget)) .. suffix
    add(name, size - close, { buf = buf, switcher = compact })
    add('×', close, { buf = buf, close = true })
  end
  if paged then add('›', nav, { step = 1, disabled = first + count > #buffers }) end
  if more_width > 0 then add('More', more_width, { menu = true }) end
  local config = { relative = 'editor', row = 0, col = 0, width = width, height = height,
    border = 'none', style = 'minimal', focusable = true, mouse = true, zindex = 25 }
  if not valid(state.tabs) then
    local buf = api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden, vim.bo[buf].filetype = 'wipe', 'agent-mobile-tabs'
    state.tabs = api.nvim_open_win(buf, false, config)
    state.tabs_lines = nil
    vim.w[state.tabs].agent_mobile_tabs = true
    for option, value in pairs({ winbar = '', wrap = false, number = false, relativenumber = false,
      signcolumn = 'no', foldcolumn = '0', statuscolumn = '', cursorline = false,
      winhighlight = 'Normal:AgentActivity,NormalNC:AgentActivity' }) do vim.wo[state.tabs][option] = value end
  else
    local actual = api.nvim_win_get_config(state.tabs)
    if actual.width ~= width or actual.height ~= height then api.nvim_win_set_config(state.tabs, config) end
  end
  local visible = height == 1 and { lines[2] } or (height == 2 and { lines[2], lines[3] } or lines)
  if not vim.deep_equal(state.tabs_lines, visible) or state.tabs_active ~= state.buf
    or state.tabs_drawn_first ~= first or not vim.deep_equal(state.tabs_buffers, buffers) then
    local buf = api.nvim_win_get_buf(state.tabs)
    if not vim.deep_equal(state.tabs_lines, visible) then
      vim.bo[buf].modifiable = true
      api.nvim_buf_set_lines(buf, 0, -1, false, visible)
      vim.bo[buf].modifiable = false
      vim.bo[buf].modified = false
    end
    api.nvim_buf_clear_namespace(buf, tabs_ns, 0, -1)
    for _, control in ipairs(controls) do
      for row = 1, height do
        local range = control.ranges[row + (height < 3 and 1 or 0)]
        api.nvim_buf_set_extmark(buf, tabs_ns, row - 1, range[1], { end_col = range[2],
          hl_group = control.close and 'AgentTabClose' or (control.disabled and 'Comment'
            or (control.buf == state.buf and 'AgentActivityActive' or 'AgentActivity')) })
      end
    end
    state.tabs_lines, state.tabs_active = visible, state.buf
    state.tabs_buffers = buffers
    state.tabs_drawn_first = first
  end
  state.tab_controls = controls
  bind_focus(state, 'tabs', state.tabs, controls, function(control) M.tab_click(control.first, false) end)
end
function M.tab_click(column, double)
  local state = M.state()
  if not state then return end
  for _, control in ipairs(state.tab_controls or {}) do
    if column >= control.first and column <= control.last then
      if control.disabled then return end
      if control.menu then M.menu()
      elseif control.switcher then M.buffers()
      elseif control.step then
        state.tabs_first = math.max(1, state.tabs_first + control.step * state.tabs_capacity)
        M.tabs(state)
      elseif control.close then ui.close_buffer(control.buf)
      else ui.buffer(control.buf, double and 2 or 1) end
      if state.kind == 'terminal' then resume_input(state.win) end
      vim.schedule(M.update)
      return
    end
  end
end
function M.status(state)
  local line = api.nvim_eval_statusline(ui.render(), { maxwidth = vim.o.columns }).str
  local chrome = M.chrome(state)
  local padding = chrome.navigation > 0 and 0 or chrome.padding
  local lines = {}
  for row = 1, padding do
    local tree = require('neo-tree.sources.manager').get_state_for_window(state.win)
    lines[row] = row == 1 and (' ' .. M.short_name(tree and tree.path or 'Files', math.max(1, vim.o.columns - 2))) or ''
  end
  lines[#lines + 1] = line
  state.status_height = #lines
  local config = { relative = 'editor', row = vim.o.lines - vim.o.cmdheight - #lines, col = 0,
    width = vim.o.columns, height = #lines, border = 'none', style = 'minimal', focusable = true, mouse = true, zindex = 25 }
  if not valid(state.status) then
    local buf = api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden, vim.bo[buf].filetype = 'wipe', 'agent-mobile-status'
    state.status = api.nvim_open_win(buf, false, config)
    state.status_lines = nil
    vim.w[state.status].agent_mobile_status = true
    for option, value in pairs({ winbar = '', wrap = false, number = false, relativenumber = false,
      signcolumn = 'no', foldcolumn = '0', statuscolumn = '', cursorline = false,
      winhighlight = 'Normal:StatusLine,NormalNC:StatusLine' }) do vim.wo[state.status][option] = value end
  else
    local actual = api.nvim_win_get_config(state.status)
    if actual.width ~= config.width or actual.row ~= config.row or actual.height ~= config.height then api.nvim_win_set_config(state.status, config) end
  end
  if not vim.deep_equal(state.status_lines, lines) then
    local buf = api.nvim_win_get_buf(state.status)
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    vim.bo[buf].modified = false
    state.status_lines = lines
  end
  local first = line:match('()(%[ [^%]]+ %])%s*$')
  state.layout_first = first and vim.fn.strdisplaywidth(line:sub(1, first - 1)) + 1
  first = line:find('[ More ]', 1, true)
  state.more_first = first and vim.fn.strdisplaywidth(line:sub(1, first - 1)) + 1
end
function M.navigation(state)
  local chrome = M.chrome(state)
  if chrome.navigation == 0 then
    if valid(state.navigation) then api.nvim_win_close(state.navigation, true) end
    state.navigation, state.nav_controls, state.navigation_lines = nil, {}, nil
    return
  end
  local width = vim.o.columns
  local back_width = math.min(8, math.floor(width / 2))
  local up_width = math.min(6, width - back_width - 1)
  local files_toggle = state.kind == 'files' and chrome.toolbar == 0
  local label = files_toggle and 'Files' or (width < 16 and 'Code' or 'Editor')
  local back = (state.kind ~= 'files' or files_toggle) and M.button_lines(label, back_width, M.icon(label))
  local up = state.kind == 'files' and M.button_lines('Up', up_width, M.icon('Up'))
  local controls = {}
  if back then controls[#controls + 1] = { key = files_toggle and 'files' or 'editor', label = label, first = 1, last = back_width } end
  if up then controls[#controls + 1] = { key = 'parent', label = 'Up', first = back_width + 2, last = back_width + 1 + up_width } end
  local lines = {}
  for row = 1, chrome.padding do
    local tree = require('neo-tree.sources.manager').get_state_for_window(state.win)
    lines[row] = row == 1 and (' ' .. M.short_name(tree and tree.path or 'Files', math.max(1, width - 2))) or ''
  end
  for row = 1, chrome.navigation do
    local text = (back and back[row] or string.rep(' ', back_width)) .. ' ' .. (up and up[row] or string.rep(' ', up_width))
    lines[#lines + 1] = text .. string.rep(' ', math.max(0, width - vim.fn.strdisplaywidth(text)))
  end
  state.nav_padding, state.nav_controls = chrome.padding, controls
  local config = { relative = 'editor', row = vim.o.lines - vim.o.cmdheight - 1 - #lines, col = 0,
    width = width, height = #lines, border = 'none', style = 'minimal', focusable = true, mouse = true, zindex = 25 }
  if not valid(state.navigation) then
    local buf = api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden, vim.bo[buf].filetype = 'wipe', 'agent-mobile-navigation'
    state.navigation = api.nvim_open_win(buf, false, config)
    state.navigation_lines = nil
    vim.w[state.navigation].agent_mobile_navigation = true
    for option, value in pairs({ winbar = '', wrap = false, number = false, relativenumber = false,
      signcolumn = 'no', foldcolumn = '0', statuscolumn = '', cursorline = false,
      winhighlight = 'Normal:AgentActivity,NormalNC:AgentActivity' }) do vim.wo[state.navigation][option] = value end
  else
    local actual = api.nvim_win_get_config(state.navigation)
    if actual.width ~= config.width or actual.row ~= config.row or actual.height ~= config.height then
      api.nvim_win_set_config(state.navigation, config)
    end
  end
  if not vim.deep_equal(state.navigation_lines, lines) then
    local buf = api.nvim_win_get_buf(state.navigation)
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    vim.bo[buf].modified = false
    state.navigation_lines = lines
  end
  bind_focus(state, 'navigation', state.navigation, controls,
    function(control) M.navigation_click(control.first, (state.nav_padding or 0) + 2) end, state.nav_padding or 0)
end
function M.navigation_click(column, row)
  local state = M.state()
  if not state or row <= (state.nav_padding or 0) then return end
  for _, control in ipairs(state.nav_controls or {}) do
    if column >= control.first and column <= control.last then
      if control.key == 'parent' then M.parent()
      elseif control.key == 'files' then ui.files()
      else ui.editor() end
      return
    end
  end
end
function M.toolbar(state)
  local chrome = M.chrome(state)
  if chrome.toolbar == 0 then
    if valid(state.toolbar) then api.nvim_win_close(state.toolbar, true) end
    state.toolbar, state.controls = nil, {}
    return
  end
  local review = ui.browser_review_available()
  local columns = vim.o.columns
  local review_state = state.kind == 'compare' or state.kind == 'working'
    or state.kind == 'staged' or state.kind == 'history'
  local include_files = (state.kind == 'editor' or state.kind == 'files' or review_state)
    and columns >= 32
  local controls = {}
  local used = 6 -- the More target
  local function add(key, label)
    local size = vim.fn.strdisplaywidth(label) + 2
    if used + size <= columns then
      controls[#controls + 1] = { key = key, label = label }
      used = used + size
    end
  end
  if include_files then
    controls[#controls + 1] = { key = 'files', label = 'Files' }
    used = used + 7
  end
  if review then add('browser_review', ui.browser_review_label(true)) end
  if state.kind == 'files' then
    add('path_menu', 'Path'); add('diff', 'Changes'); add('find', 'Find')
  elseif state.kind == 'terminal' then
    add('terminal_interrupt', 'Ctrl-C'); add('terminal_paste', 'Paste')
    add('diff', 'Changes'); add('find', 'Find')
  elseif review_state then
    if ui.review_notes_available() then add('review_notes', ui.review_notes_label()) end
    if columns >= 60 and ui.review_notes_available() then add('review_note', 'Add note') end
    if columns >= 60 and ui.last_turn_available() then add('last_turn', ui.last_turn_label()) end
  elseif state.kind == 'lastturn' then
    add('last_turn_files', 'Files'); add('change_mode', 'Scope'); add('last_turn_history', 'History')
    if ui.review_notes_available() then add('review_notes', ui.review_notes_label()) end
    if require('last_turn').new_changes_pending() then add('last_turn_new', 'New') end
  else
    if ui.review_notes_available() then
      add('review_notes', ui.review_notes_label())
      if columns >= 60 then add('review_note', 'Add note') end
    end
  end
  controls[#controls + 1] = { key = 'more', label = 'More' }
  local lines = draw_buttons(controls, vim.o.columns)
  local config = { relative = 'editor', row = chrome.tabs, col = 0,
    width = vim.o.columns, height = 3, border = 'none', style = 'minimal', focusable = true, mouse = true, zindex = 25 }
  if not valid(state.toolbar) then
    local buf = api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = 'wipe'
    vim.bo[buf].filetype = 'agent-mobile-toolbar'
    state.toolbar = api.nvim_open_win(buf, false, config)
    state.toolbar_lines = nil
    vim.w[state.toolbar].agent_mobile_toolbar = true
    vim.wo[state.toolbar].winbar = ''
    vim.wo[state.toolbar].wrap = false
    vim.wo[state.toolbar].number = false
    vim.wo[state.toolbar].relativenumber = false
    vim.wo[state.toolbar].signcolumn = 'no'
    vim.wo[state.toolbar].cursorline = false
    vim.wo[state.toolbar].winhighlight = 'Normal:AgentActivity,NormalNC:AgentActivity'
  else
    local actual = api.nvim_win_get_config(state.toolbar)
    if actual.width ~= config.width or actual.row ~= config.row then api.nvim_win_set_config(state.toolbar, config) end
  end
  local changed = not vim.deep_equal(state.toolbar_lines, lines)
  if changed then
    local buf = api.nvim_win_get_buf(state.toolbar)
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    vim.bo[buf].modified = false
    state.toolbar_lines = lines
  end
  local active = state.kind == 'files' and 'files' or (state.kind == 'terminal' and 'terminal' or nil)
  if changed or state.toolbar_active ~= active then
    local buf = api.nvim_win_get_buf(state.toolbar)
    api.nvim_buf_clear_namespace(buf, toolbar_ns, 0, -1)
    for _, control in ipairs(controls) do
      if control.key == active then
        for row, line in ipairs(lines) do
          local first = #vim.fn.strcharpart(line, 0, control.first - 1)
          local last = #vim.fn.strcharpart(line, 0, control.last)
          api.nvim_buf_set_extmark(buf, toolbar_ns, row - 1, first, { end_col = last, hl_group = 'AgentActivityActive' })
        end
      end
    end
    state.toolbar_active = active
  end
  state.controls = controls
  bind_focus(state, 'toolbar', state.toolbar, controls, function(control) M.toolbar_click(control.first) end)
end
function M.toolbar_click(column)
  local state = M.state()
  if not state then return end
  for _, control in ipairs(state.controls or {}) do
    if column >= control.first and column <= control.last then
      if M[control.key] then M[control.key]() else ui[control.key]() end
      return
    end
  end
end
function M.leave()
  local current = api.nvim_get_current_tabpage()
  local terminal, initial, review, files
  for tab, state in pairs(M.states) do
    if valid(state.panel_header) then pcall(api.nvim_win_close, state.panel_header, true) end
    if valid(state.panel_list) then pcall(api.nvim_win_close, state.panel_list, true) end
    state.panel_header, state.panel_list, state.panel_data = nil, nil, nil
    if valid(state.tabs) then api.nvim_win_close(state.tabs, true) end
    if valid(state.status) then api.nvim_win_close(state.status, true) end
    if valid(state.toolbar) then api.nvim_win_close(state.toolbar, true) end
    if valid(state.navigation) then api.nvim_win_close(state.navigation, true) end
    if valid(state.win) then
      if state.kind == 'files' then M.remember_files(state); if tab == current then files = state.files end end
      if tab == current and state.review and (state.kind == 'working' or state.kind == 'staged' or state.kind == 'compare' or state.kind == 'history' or state.kind == 'lastturn') then
        state.review.mobile_view = api.nvim_win_call(state.win, vim.fn.winsaveview)
        if state.review.inline_active and state.review.inline then
          state.review.inline.preview = state.review.mobile_view
          state.review.inline_files = state.review.inline_files or {}
          state.review.inline_files[state.review.inline.file] = state.review.mobile_view
        end
        review = state.review
      end
      M.remember(state)
      if tab == current and state.kind == 'terminal' then terminal = ui.terminal_buf end
      if tab == current and not state.desktop then initial = true end
      state.token = nil
      api.nvim_win_close(state.win, false)
      if valid(state.origin) then
        api.nvim_win_call(state.origin, function()
          if state.buf and is_file(state.buf) then api.nvim_set_current_buf(state.buf) end
          if state.view then vim.fn.winrestview(state.view) end
          local saved = state.desktop
          if saved then
            if saved.columns == vim.o.columns and saved.lines == vim.o.lines then pcall(vim.cmd, saved.restore) end
            for win, size in pairs(saved.panels) do
              if valid(win) then
                if size.width then api.nvim_win_set_width(win, size.width) end
                if size.height then api.nvim_win_set_height(win, size.height) end
              end
            end
          end
        end)
        if tab == current then ui.edit_win = state.origin; api.nvim_set_current_win(state.origin) end
      end
    end
    if state.patch and api.nvim_buf_is_valid(state.patch) then api.nvim_buf_delete(state.patch, { force = true }) end
  end
  if M.popup and M.popup.panel then
    local popup = M.popup
    M.popup = nil
    if popup.on_close then pcall(popup.on_close, false) end
  end
  M.states = {}
  vim.o.showtabline = M.saved_tabline or 2
  if M.saved_cmdheight then vim.o.cmdheight = M.saved_cmdheight end
  M.saved_tabline = nil
  M.saved_cmdheight = nil
  if initial then ui.show_tree() end
  if terminal and api.nvim_buf_is_valid(terminal) then
    local win = vim.fn.bufwinid(terminal)
    if win > 0 then api.nvim_set_current_win(win); vim.cmd.startinsert() else ui.terminal() end
  end
  if review then ui.restore_review(review) end
  if files then
    require('neo-tree.command').execute({ action = 'focus', source = 'filesystem', position = 'left', dir = files.path,
      reveal_file = files.selected, reveal = false })
    local tree = require('neo-tree.sources.manager').get_state('filesystem')
    tree.agent_restore_files = files
    if M.restore_files_view(tree, files, false) then tree.agent_restore_files = nil end
  end
end
function M.update()
  if #api.nvim_list_uis() == 0 then return end
  local compact = M.mode == 'mobile' or (M.mode == 'auto'
    and (vim.o.columns < (M.mobile and 112 or 100) or vim.o.lines < (M.mobile and 26 or 22)))
  local input = vim.fn.mode()
  local previous_win = api.nvim_get_current_win()
  local transition = M.mobile ~= compact
  if M.popup and not M.popup.panel and M.popup.picker.shown and not M.popup.picker.closed then
    M.popup.win, M.popup.header_win = M.popup.picker.list.win.win, M.popup.picker.layout.root.win
    -- The pinned Snacks version does not pass Neovim's mouse window option.
    if valid(M.popup.header_win) and not api.nvim_win_get_config(M.popup.header_win).mouse then
      api.nvim_win_set_config(M.popup.header_win, { mouse = true })
    end
    M.draw_menu_header()
  end
  local mobile_chrome = vim.w.agent_mobile_main or vim.w.agent_mobile_toolbar or vim.w.agent_mobile_tabs
    or vim.w.agent_mobile_navigation or vim.w.agent_mobile_status or vim.w.agent_mobile_panel
  if M.mobile and not compact and api.nvim_win_get_config(0).relative ~= '' and not mobile_chrome then
    M.ensure(); ui.picker_headers(); return
  end
  if M.mobile and not compact then
    stop_input(); M.mobile = false; M.leave()
  else
    if compact and not M.mobile then
      M.saved_tabline, M.saved_cmdheight = vim.o.showtabline, vim.o.cmdheight
      vim.o.showtabline = 0
    end
    M.mobile = compact
    if compact then M.ensure() end
  end
  if not M.mobile then M.capture_desktop() end
  if (input:find('^i') or input == 't') and (transition or previous_win ~= api.nvim_get_current_win() or vim.fn.mode() == 'n') then
    local win = api.nvim_get_current_win()
    if is_file(api.nvim_win_get_buf(win)) or vim.bo[api.nvim_win_get_buf(win)].buftype == 'terminal' then resume_input(win) end
  end
  ui.picker_headers()
  vim.cmd.redrawtabline()
end
function M.set_mode(mode)
  assert(mode == 'auto' or mode == 'mobile' or mode == 'desktop', 'Use auto, mobile or desktop')
  M.mode = mode
  M.update()
  vim.schedule(function() pcall(require('last_turn').sync_layout) end)
end
function M.layout_control()
  local label = M.mode:sub(1, 1):upper() .. M.mode:sub(2)
  local brief = vim.o.columns < 40 or (M.mobile and M.state() and M.state().notice)
  if M.mode == 'auto' then label = not brief and ('Auto · ' .. (M.mobile and 'Mobile' or 'Desktop')) or ('Auto:' .. (M.mobile and 'M' or 'D')) end
  return '%@v:lua.AgentLayout.layout_menu@[ ' .. (not brief and '▦ Layout: ' or '') .. label .. ' ]%X '
end
function M.layout_menu()
  M.ignore_release = true
  local state = M.state()
  if M.mobile and state and valid(state.win) then api.nvim_set_current_win(state.win) end
  local origin = api.nvim_get_current_buf()
  local restore_input = vim.fn.mode():find('^i') or vim.bo[origin].buftype == 'terminal'
  local entries = {}
  for _, mode in ipairs({ 'auto', 'mobile', 'desktop' }) do
    local label = mode:sub(1, 1):upper() .. mode:sub(2)
    entries[#entries + 1] = { label = label .. (M.mode == mode and ' ✓' or ''),
      action = function()
        M.set_mode(mode)
        vim.schedule(function()
          if restore_input and api.nvim_get_current_buf() == origin then resume_input(api.nvim_get_current_win()) end
        end)
      end }
  end
  M.actions(entries, 'Layout', nil, true)
end
function M.setup(agent_ui)
  ui = agent_ui
  _G.AgentLayout = M
  define_highlights()
  if M.mode ~= 'auto' and M.mode ~= 'mobile' and M.mode ~= 'desktop' then M.mode = 'auto' end
  api.nvim_create_user_command('UIMode', function(args)
    if args.args == '' then vim.notify(M.mode .. ' (' .. (M.mobile and 'mobile' or 'desktop') .. ')')
    else M.set_mode(args.args) end
  end, { nargs = '?', complete = function() return { 'auto', 'mobile', 'desktop' } end })
  api.nvim_create_autocmd({ 'UIEnter', 'VimResized', 'WinResized', 'TabEnter' }, {
    group = api.nvim_create_augroup('ResponsiveLayout', { clear = true }), callback = function() vim.schedule(M.update) end,
  })
  api.nvim_create_autocmd('WinEnter', { group = 'ResponsiveLayout', callback = function() vim.schedule(M.refresh_focus) end })

  api.nvim_create_autocmd({ 'BufAdd', 'BufDelete', 'BufFilePost', 'BufModifiedSet', 'BufWritePost' }, {
    group = 'ResponsiveLayout', callback = function(event)
      if event.event == 'BufDelete' then
        for _, origins in pairs(M.file_returns) do origins[event.buf] = nil end
      end
      vim.schedule(M.update)
    end,
  })
  api.nvim_create_autocmd('InsertEnter', { group = 'ResponsiveLayout', callback = function()
    local state = M.state()
    if M.mobile and state and state.kind == 'editor' and M.chrome(state).compact and state.show_tools then
      state.show_tools = false; vim.schedule(M.update)
    end
  end })
  api.nvim_create_autocmd({ 'BufWinEnter', 'WinEnter', 'FileType' }, {
    group = 'ResponsiveLayout', callback = function()
      vim.schedule(function()
        local state = M.state()
        if M.mobile and state and valid(state.win) then
          local buf = api.nvim_win_get_buf(state.win)
          if state.kind == 'editor' or (is_file(buf) and buf ~= state.buf) then M.remember(state) end
          M.decorate(state)
        end
        M.update()
      end)
    end,
  })
  require('neo-tree.events').subscribe({ event = 'after_render', id = 'agent-mobile-cards', handler = function(state)
    local main = M.state()
    if M.mobile and main and main.kind == 'files' and main.win == state.winid then M.tree_cards(main) end
    if not M.mobile and state.agent_restore_files and M.restore_files_view(state, state.agent_restore_files, false) then
      state.agent_restore_files = nil
    end
  end })
  api.nvim_create_autocmd({ 'CursorMoved', 'WinScrolled' }, { group = 'ResponsiveLayout', callback = function()
    vim.schedule(function()
    if M.popup then M.draw_menu_header() end
    local main = M.state()
    if M.mobile and main and main.kind == 'files' and api.nvim_get_current_win() == main.win then
      local state = require('neo-tree.sources.manager').get_state_for_window(main.win)
      if state then M.tree_selection(state) end
    end
    end)
  end })
  api.nvim_create_autocmd({ 'CursorMoved', 'CursorMovedI', 'TextChanged', 'TextChangedI' }, {
    group = 'ResponsiveLayout', callback = function()
      vim.schedule(function()
        local state = M.state()
        if M.mobile and state and valid(state.win) then M.status(state) end
      end)
    end,
  })
  api.nvim_create_autocmd('TabClosed', { group = 'ResponsiveLayout', callback = function()
    vim.schedule(function()
      for tab in pairs(M.file_states) do if not api.nvim_tabpage_is_valid(tab) then M.file_states[tab] = nil end end
      for tab in pairs(M.file_returns) do if not api.nvim_tabpage_is_valid(tab) then M.file_returns[tab] = nil end end
      for tab in pairs(M.desktop) do if not api.nvim_tabpage_is_valid(tab) then M.desktop[tab] = nil end end
      for tab, state in pairs(M.states) do
        if not api.nvim_tabpage_is_valid(tab) then
          state.token = nil
          if state.patch and api.nvim_buf_is_valid(state.patch) then api.nvim_buf_delete(state.patch, { force = true }) end
          M.states[tab], M.desktop[tab] = nil, nil
        end
      end
    end)
  end })
  M.update()
end
return M
