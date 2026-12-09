local root = vim.fn.tempname()
vim.fn.mkdir(root .. '/folder', 'p'); root = vim.uv.fs_realpath(root)
assert(vim.system({ 'git', 'init', '-q', root }):wait().code==0)
vim.fn.writefile({ 'KEEP' }, root .. '/keep.txt')
for i = 1, 24 do vim.fn.writefile({ 'FILE ' .. i }, ('%s/folder/item-%02d.txt'):format(root, i)) end
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE', '--cmd',
  "lua vim.api.nvim_create_autocmd('VimEnter',{once=true,callback=function() require('neo-tree').ensure_config().filesystem.use_libuv_file_watcher=false end})",
}, { rpc = true, cwd = root, env = { NVIM_UI = 'mobile' } })
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function wait(code, ...)
  local args = { ... }
  assert(vim.wait(8000, function() local value=lua(code,unpack(args));return value~=vim.NIL and value end,20),code)
end
local function click(win, line, col)
  local point=lua([[vim.cmd.redraw();local w,l,c=...;local p=vim.fn.screenpos(w,l,vim.fn.virtcol2col(w,l,c));assert(p.row>0);return {p.row-1,p.col-1}]],win,line,col)
  -- Keep press/release atomic: a delayed tree_selection can shift cards between them.
  rpc('nvim_input_mouse','left','press','',0,point[1],point[2])
  rpc('nvim_input_mouse','left','release','',0,point[1],point[2])
end
local function close(buf)
  local point=lua([[local s=AgentLayout.state();for _,c in ipairs(s.tab_controls or {}) do
    if c.buf==... and c.close then return {s.tabs,2,c.first} end end;error('No close button')]],buf)
  click(unpack(point))
end
local target = root .. '/folder/item-20.txt'
local function open_from_files()
  lua("if AgentLayout.state().kind~='files' then AgentUI.files() end")
  wait([[local s=AgentLayout.state();local t=require('neo-tree.sources.manager').get_state_for_window(s.win)
    return s.kind=='files' and t and t.tree and t.tree:get_node(...)~=nil]],target)
  wait([[local s=AgentLayout.state();local t=require('neo-tree.sources.manager').get_state_for_window(s.win)
    local _,first,last=t.tree:get_node(...);return last-first==2]],target)
  lua([[local s=AgentLayout.state();local t=require('neo-tree.sources.manager').get_state_for_window(s.win)
    require('neo-tree.ui.renderer').focus_node(t,...,true)]],target)
  wait([[local s=AgentLayout.state();local t=require('neo-tree.sources.manager').get_state_for_window(s.win)
    return t.tree:get_node():get_id()==...]],target)
  local point=lua([[local s=AgentLayout.state();local t=require('neo-tree.sources.manager').get_state_for_window(s.win)
    -- Let focus/scroll callbacks settle, then pin the target card to the top.
    vim.wait(80,function()return false end)
    vim.api.nvim_win_call(s.win,function()vim.cmd('normal! zt')end)
    vim.wait(80,function()return false end)
    local _,row=t.tree:get_node(...);return {s.win,row+1,4}]],target)
  click(unpack(point))
  wait("local s=AgentLayout.state();return s.kind=='editor' and vim.api.nvim_buf_get_name(s.buf)==...",target)
  return lua('return AgentLayout.state().buf')
end
local function returned()
  wait([[local s=AgentLayout.state();if s.kind~='files' or s.restore_files then return false end
    local t=require('neo-tree.sources.manager').get_state_for_window(s.win)
    return t and t.tree and t.tree:get_node():get_id()==...]],target)
  lua([[local s=AgentLayout.state();local t=require('neo-tree.sources.manager').get_state_for_window(s.win)
    assert(t.path==...,'Files returned to another directory')
    assert(t.tree:get_node():get_id()==select(2,...),'Files lost selection')
    assert((t.tree:get_node(vim.fn.line('w0',s.win))):get_id()==s.files.top,'Files lost scroll position')]],root .. '/folder',target)
end
local ok,err=pcall(function()
  rpc('nvim_ui_attach',60,24,{rgb=true});lua('vim.o.mousetime=1')
  local keep=lua('return AgentUI.open_file(...,true)',root .. '/keep.txt')
  lua('AgentLayout.files(...)',root .. '/folder')
  wait("return AgentLayout.state().kind=='files'")
  lua('AgentUI.editor()')
  local buf=open_from_files();close(buf);returned()
  buf=open_from_files()
  lua("AgentLayout.set_mode('desktop');AgentLayout.set_mode('mobile')")
  wait("return AgentLayout.active() and AgentLayout.state().kind=='editor'")
  close(buf);returned()
  buf=open_from_files();close(keep)
  assert(lua("return AgentLayout.state().kind=='editor' and AgentLayout.state().buf==...",buf),'closing a background tab changed the view')
  lua("vim.api.nvim_buf_set_lines(...,0,1,false,{'UNSAVED'})",buf)
  close(buf);rpc('nvim_input','<Esc>')
  wait("return AgentLayout.state().kind=='editor' and vim.bo[...].buflisted and vim.bo[...].modified",buf)
  lua('vim.bo[...].modified=false',buf);close(buf);returned()
  lua('AgentUI.editor();AgentUI.open_file(...,true)',root .. '/keep.txt')
  close(lua('return AgentLayout.state().buf'))
  assert(lua("return AgentLayout.state().kind=='editor'"),'closing a file opened outside Files changed the view')
end)
if not ok then pcall(function()print(vim.inspect(lua([[local s=AgentLayout.state();return {kind=s.kind,buf=s.buf,returns=s.file_returns,
  files=s.files,restore=s.restore_files,ft=vim.bo.filetype,messages=vim.api.nvim_exec2('messages',{output=true}).output}]])))end)end
pcall(rpc,'nvim_command','qa!');vim.fn.jobstop(child);vim.fn.delete(root,'rf')
if not ok then error(err)end
print('PASS: mobile file close returns to Files with directory/selection/scroll, background and cancelled closes keep the editor')
