-- Mobile keyboard focus: startup toolbar and file-list edge navigation.
local root = vim.fn.tempname(); vim.fn.mkdir(root, 'p')
vim.fn.writefile({ 'one' }, root .. '/alpha.txt')
vim.fn.writefile({ 'two' }, root .. '/beta.txt')
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE' }, {
  rpc = true, cwd = root, env = { NVIM_UI = 'mobile' },
})
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function wait(code, ...)
  local args = { ... }
  assert(vim.wait(10000, function() local value = lua(code, unpack(args)); return value ~= vim.NIL and value end, 30), code)
end
local ok, err = pcall(function()
  rpc('nvim_ui_attach', 40, 24, { rgb = true })
  wait('return AgentLayout.active() and AgentLayout.state()~=nil')
  assert(lua('return vim.api.nvim_get_current_win()==AgentLayout.state().toolbar'),
    'mobile startup did not focus the toolbar')
  rpc('nvim_input', '<Right>')
  wait('return AgentLayout.state().chrome_focus.toolbar==2')
  rpc('nvim_input', '<Left>')
  wait('return AgentLayout.state().chrome_focus.toolbar==1')

  lua('AgentLayout.files(...)', root)
  wait("return AgentLayout.state().kind=='files' and vim.bo.filetype=='neo-tree'")
  lua([[local s=AgentLayout.state();local t=require('neo-tree.sources.manager').get_state_for_window(s.win)
    local nodes=t.tree:get_nodes();local _,first,last=t.tree:get_node(nodes[1]:get_id())
    vim.api.nvim_set_current_win(s.win);vim.api.nvim_win_set_cursor(s.win,{math.floor((first+last)/2),0})]])
  rpc('nvim_input', '<Up>')
  wait('return vim.api.nvim_get_current_win()==AgentLayout.state().toolbar')

  lua([[local s=AgentLayout.state();local t=require('neo-tree.sources.manager').get_state_for_window(s.win)
    local nodes=t.tree:get_nodes();local _,first,last=t.tree:get_node(nodes[#nodes]:get_id())
    vim.api.nvim_set_current_win(s.win);vim.api.nvim_win_set_cursor(s.win,{math.floor((first+last)/2),0})]])
  rpc('nvim_input', '<Down>')
  wait('return vim.api.nvim_get_current_win()==AgentLayout.state().navigation')
end)
pcall(rpc, 'nvim_command', 'qa!'); vim.fn.jobwait({ child }, 3000); vim.fn.delete(root, 'rf'); assert(ok, err)
print('PASS: mobile startup focus and file-list edge navigation')