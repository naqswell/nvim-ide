-- UI selects the same comparison for either provider; provider I/O is checked separately.
local root = vim.fn.tempname()
vim.fn.mkdir(root .. '/bin', 'p')
vim.fn.writefile({ '#!/bin/sh', 'exit 0' }, root .. '/bin/pln')
vim.uv.fs_chmod(root .. '/bin/pln', 493)
local function git(...)
  local cmd = { 'git', '-C', root }; vim.list_extend(cmd, { ... })
  local result = vim.system(cmd, { text = true }):wait()
  assert(result.code == 0, result.stderr); return vim.trim(result.stdout)
end
git('init', '-qb', 'develop')
vim.fn.writefile({ 'BASE' }, root .. '/file.txt'); git('add', '.')
git('-c', 'user.name=Check', '-c', 'user.email=test@example.invalid', '-c', 'commit.gpgsign=false', 'commit', '-qm', 'base')
local base = git('rev-parse', 'HEAD')
git('checkout', '-qb', 'task/compare')
vim.fn.writefile({ 'TASK' }, root .. '/file.txt'); git('add', '.')
git('-c', 'user.name=Check', '-c', 'user.email=test@example.invalid', '-c', 'commit.gpgsign=false', 'commit', '-qm', 'task')
local head = git('rev-parse', 'HEAD')
vim.fn.writefile({ 'PENDING' }, root .. '/file.txt')
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE' }, {
  rpc = true, cwd = root, env = { NVIM_UI = 'desktop', TESSERA_NVIM_REVIEW = 'plannotator', PATH = root .. '/bin:' .. vim.env.PATH },
})
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function wait(code, ...)
  local args={...}
  assert(vim.wait(12000, function() local v = lua(code, unpack(args)); return v ~= vim.NIL and v end, 30), code)
end
local ok, err = pcall(function()
  rpc('nvim_ui_attach', 220, 45, { rgb = true })
  lua([[require('browser_review').open=function(root,revs) _G.review_call={root,revs} end]])
  lua('AgentUI.open_file(...,true);AgentUI.diff()', root .. '/file.txt')
  wait("local v=require('diffview.lib').get_current_view();return v and v.cur_entry and v.cur_layout.b:is_file_open()")
  wait('return AgentUI.browser_review_available()')
  assert(lua('return AgentUI.browser_review_label()') == 'Review')
  assert(lua([[return AgentUI.tabline():find('AgentUI.review_inbox',1,true)~=nil]]), 'Inbox missing from desktop review bar')
  lua('AgentUI.browser_review()')
  assert(lua('return review_call[2][1]') == 'working')
  lua([[local root,base,head=...; AgentUI.restore_review({root=root,mode='compare',revision=base..'..'..head,files={}})]], root, base, head)
  wait("local v=require('diffview.lib').get_current_view();return v and v.cur_entry and v.cur_layout.b:is_file_open()")
  wait('return AgentUI.browser_review_available()')
  lua('AgentUI.browser_review()')
  assert(lua('return review_call[2][1]') == head and lua('return review_call[2][2]') == base)
  lua("AgentLayout.set_mode('mobile')")
  rpc('nvim_ui_try_resize', 40, 24)
  wait("return AgentLayout.state().kind=='compare'")
  wait([[local found={};for _,c in ipairs(AgentLayout.state().controls) do found[c.key]=c.label end;return found.browser_review=='Review' and found.change_mode~=nil]])
  lua('AgentUI.browser_review()')
  assert(lua('return review_call[2][1]') == head and lua('return review_call[2][2]') == base)
  for _, width in ipairs({ 40, 32, 24 }) do
    rpc('nvim_ui_try_resize', width, 24)
    wait('return vim.api.nvim_win_get_width(AgentLayout.state().toolbar)==...', width)
    assert(lua('return vim.api.nvim_win_get_height(AgentLayout.state().toolbar)') == 3, 'Touch target height shrank')
    local control = lua([[local s=AgentLayout.state();local last=0;local found
      for _,c in ipairs(s.controls) do
        assert(c.first>last and c.last<=vim.o.columns, 'Overlapping or clipped button');last=c.last
        if c.key=='browser_review' then found=c;assert(c.label=='Review');assert(c.last-c.first+1>=8) end
      end
      assert(found, 'Review is inaccessible');local p=vim.api.nvim_win_get_position(s.toolbar)
      return {row=p[1]+2,col=p[2]+found.last-1} ]])
    lua('review_call=nil')
    rpc('nvim_input_mouse','left','press','',0,control.row,control.col)
    vim.wait(40, function() return false end)
    rpc('nvim_input_mouse','left','release','',0,control.row,control.col)
    wait('return review_call~=nil')
    assert(lua('return review_call[2][1]')==head and lua('return review_call[2][2]')==base, 'Border click lost comparison')
    local inbox = lua([[for _,c in ipairs(AgentLayout.state().controls) do if c.key=='review_inbox' then
      assert(c.label=='Inbox' and c.last-c.first+1>=7);local p=vim.api.nvim_win_get_position(AgentLayout.state().toolbar)
      return {row=p[1]+2,col=p[2]+c.last-1} end end;error('Inbox missing')]])
    lua('AgentUI.review_inbox=function() inbox_opened=true end;inbox_opened=false')
    rpc('nvim_input_mouse','left','press','',0,inbox.row,inbox.col)
    rpc('nvim_input_mouse','left','release','',0,inbox.row,inbox.col)
    wait('return inbox_opened==true')
    if width>=40 then
      assert(lua([[for _,c in ipairs(AgentLayout.state().controls) do if c.key=='change_mode' then return true end end;return false]]), 'Changes mode is inaccessible')
    end
    lua("AgentLayout.menu('general')")
    wait('return AgentLayout.popup~=nil')
    assert(lua([[local found=false;local branch=false;local note=false;local notes=false;local lastturn=false
      for _,e in ipairs(AgentLayout.popup.entries) do
        if e.action==AgentUI.compare_branches then branch=true end
        if e.action==AgentUI.review_inbox then assert(e.label=='Inbox');found=true end
        if e.action==AgentUI.review_note then note=true end
        if e.action==AgentUI.review_notes then notes=true end
        if e.action==AgentUI.last_turn then lastturn=true end
      end;return found and branch and note and notes and lastturn]]), 'Missing compact review actions')
    lua('AgentLayout.dismiss(false)')
  end
  lua("vim.env.TESSERA_NVIM_REVIEW='none';AgentUI.refresh_browser_review()")
  assert(lua('return AgentUI.browser_review_available()') == false)
end)
pcall(rpc, 'nvim_command', 'qa!')
vim.fn.jobwait({ child }, 3000)
vim.fn.delete(root, 'rf')
assert(ok, err)
print('PASS: Plannotator desktop label; 24/32/40-column Review targets, border clicks, branch state and secondary Inbox action; disabled provider hides action')
