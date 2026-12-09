-- Mobile keyboard focus: startup toolbar, file-list edges, non-modal panel.
local root = vim.fn.tempname(); vim.fn.mkdir(root .. '/folder', 'p')
vim.fn.writefile({ 'one', 'two' }, root .. '/alpha.txt')
vim.fn.writefile({ 'two' }, root .. '/beta.txt')
vim.fn.writefile({ 'nested' }, root .. '/folder/nested.txt')
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE' }, {
  rpc = true, cwd = root, env = { NVIM_UI = 'mobile' },
})
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function wait(code, ...)
  local args = { ... }
  assert(vim.wait(10000, function() local value = lua(code, unpack(args)); return value ~= vim.NIL and value end, 30), code)
end
local function current() return lua('return vim.api.nvim_get_current_win()') end
local function select_root(which)
  lua([[local s=AgentLayout.state(); local t=require('neo-tree.sources.manager').get_state_for_window(s.win)
    local nodes=t.tree:get_nodes(); local node=...=='last' and nodes[#nodes] or nodes[1]
    local _,first,last=t.tree:get_node(node:get_id())
    vim.api.nvim_set_current_win(s.win); vim.api.nvim_win_set_cursor(s.win,{math.floor((first+last)/2),0})]], which)
end
local ok, err = pcall(function()
  rpc('nvim_ui_attach', 40, 24, { rgb = true })
  wait('return AgentLayout.active() and AgentLayout.state()~=nil')
  -- Empty startup buffer: the toolbar owns the arrows immediately.
  assert(current() == lua('return AgentLayout.state().toolbar'),
    'mobile startup did not focus the toolbar')
  rpc('nvim_input', '<Right>')
  wait('return AgentLayout.state().chrome_focus.toolbar==2')
  rpc('nvim_input', '<Left>')
  wait('return AgentLayout.state().chrome_focus.toolbar==1')

  lua('AgentLayout.files(...)', root .. '/folder')
  wait("return AgentLayout.state().kind=='files' and vim.bo.filetype=='neo-tree'")
  wait([[local s=require('neo-tree.sources.manager').get_state_for_window(AgentLayout.state().win)
    return s and s.tree and s.path==...]], root .. '/folder')
  select_root("first")
  rpc('nvim_input', '<Up>')
  wait('return vim.api.nvim_get_current_win()==AgentLayout.state().toolbar')

  select_root("last")
  rpc('nvim_input', '<Down>')
  wait('return vim.api.nvim_get_current_win()==AgentLayout.state().navigation')

  select_root("first")
  rpc('nvim_input', '<Left>')
  wait([[local s=require('neo-tree.sources.manager').get_state_for_window(AgentLayout.state().win)
    return AgentLayout.state().kind=='files' and s and s.path==...]], root)
  assert(current() == lua('return AgentLayout.state().win'), 'Left on the root left the Files content')
  assert(lua('return AgentLayout.state().kind') == 'files', 'Left on the root left the file browser')

  -- Every mobile action menu is a bottom panel, not a modal picker.
  lua('AgentLayout.files()')
  wait("return AgentLayout.state().kind=='editor'")
  lua([[AgentLayout.actions({
    { label = 'First action', action = function() vim.g.focus_panel_action='first' end },
    { label = 'Second action', action = function() vim.g.focus_panel_action='second' end },
    { label = 'Third action', action = function() vim.g.focus_panel_action='third' end },
  }, 'Focus check')]])
  wait("return AgentLayout.popup and AgentLayout.popup.title=='Focus check'")
  assert(lua('return AgentLayout.popup.panel==true'), 'mobile actions are not a non-modal panel')
  wait('return vim.api.nvim_get_current_win()==AgentLayout.popup.win')
  assert(lua([[local s=AgentLayout.state(); local p=AgentLayout.popup
    local top=vim.api.nvim_win_get_position(p.win)[1]
    local main=vim.api.nvim_win_get_position(s.win)[1]
    return vim.api.nvim_win_is_valid(s.win) and vim.api.nvim_win_get_height(s.win)>=1
      and top >= main + vim.api.nvim_win_get_height(s.win)]]), 'panel overlaps or hides the content')
  assert(lua("return vim.bo[vim.api.nvim_win_get_buf(AgentLayout.popup.win)].filetype=='agent-mobile-panel'"),
    'action panel has no dedicated window buffer')
  assert(lua([[for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local ft=vim.bo[vim.api.nvim_win_get_buf(win)].filetype
    if ft=='snacks_picker_list' or ft=='snacks_picker_input' then return false end
  end; return true]]), 'mobile action menu opened a Snacks picker')

  rpc('nvim_input', '<Down>')
  wait('return AgentLayout.popup.selected==2')
  rpc('nvim_input', '<Down>')
  wait('return AgentLayout.popup.selected==3')
  rpc('nvim_input', '<Up>')
  wait('return AgentLayout.popup.selected==2')
  assert(current() == lua('return AgentLayout.popup.win'), 'Up/Down moved focus out of the panel')

  -- Left/Right change focus between the panel and the toolbar, including
  -- at the toolbar edges, while Up/Down keep moving actions in the panel.
  rpc('nvim_input', '<Right>')
  wait('return vim.api.nvim_get_current_win()==AgentLayout.state().toolbar')
  rpc('nvim_input', '<Left>')
  wait('return vim.api.nvim_get_current_win()==AgentLayout.popup.win')
  rpc('nvim_input', '<Right>')
  wait('return vim.api.nvim_get_current_win()==AgentLayout.state().toolbar')
  local total = lua('return #(AgentLayout.state().focus_windows.toolbar.controls or {})')
  for _ = 2, total do rpc('nvim_input', '<Right>') end
  wait('return AgentLayout.state().chrome_focus.toolbar==...', total)
  rpc('nvim_input', '<Right>')
  wait('return vim.api.nvim_get_current_win()==AgentLayout.popup.win')

  rpc('nvim_input', '<CR>')
  wait('return vim.g.focus_panel_action=="second"')
  wait('return AgentLayout.popup==nil')

  lua([[AgentLayout.actions({ { label = 'Only action', action = function() end } }, 'Escape check')]])
  wait('return AgentLayout.popup and AgentLayout.popup.title=="Escape check"')
  rpc('nvim_input', '<Esc>')
  wait('return AgentLayout.popup==nil')

  -- Review scope uses the same panel.
  lua('AgentUI.change_mode()')
  wait("return AgentLayout.popup and AgentLayout.popup.title=='Review scope'")
  assert(lua('return AgentLayout.popup.panel==true'), 'Review scope is not a non-modal panel')
  rpc('nvim_input', '<Esc>')
  wait('return AgentLayout.popup==nil')

  -- Ordinary arrows still move the editor cursor and never open chrome.
  lua('AgentUI.open_file(..., true)', root .. '/alpha.txt')
  wait("return AgentLayout.state().kind=='editor' and vim.bo.filetype=='text'")
  lua('local s=AgentLayout.state(); vim.api.nvim_set_current_win(s.win); vim.api.nvim_win_set_cursor(s.win,{1,0})')
  rpc('nvim_input', '<Down>')
  wait('return vim.api.nvim_win_get_cursor(AgentLayout.state().win)[1]==2')
  assert(current() == lua('return AgentLayout.state().win'), 'editor arrow changed focus')
  rpc('nvim_input', '<Up>')
  wait('return vim.api.nvim_win_get_cursor(AgentLayout.state().win)[1]==1')
  assert(lua('return AgentLayout.popup==nil'), 'editor arrow opened the action panel')
end)
pcall(rpc, 'nvim_command', 'qa!'); vim.fn.jobwait({ child }, 3000); vim.fn.delete(root, 'rf')
assert(ok, err)
print('PASS: mobile startup focus, file-list edge navigation and non-modal action panel')