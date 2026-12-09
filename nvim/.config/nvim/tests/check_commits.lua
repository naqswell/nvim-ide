-- Real Git endpoints, initial/merge commits, pagination and phone Changes mode.
local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p'); root = vim.uv.fs_realpath(root)
local function git(...)
  local cmd = { 'git', '-C', root }; vim.list_extend(cmd, { ... })
  local r = vim.system(cmd, { text = true }):wait()
  assert(r.code == 0, r.stderr); return vim.trim(r.stdout)
end
local function commit(subject)
  git('add', '.')
  git('-c', 'user.name=Commit check', '-c', 'user.email=check@example.invalid',
    '-c', 'commit.gpgsign=false', 'commit', '--allow-empty', '-qm', subject)
  return git('rev-parse', 'HEAD')
end
git('init', '-qb', 'main')
vim.fn.writefile({ 'INITIAL' }, root .. '/sample.txt')
local initial = commit('initial')
vim.fn.writefile({ 'SELECTED' }, root .. '/sample.txt')
local selected = commit('selected')
git('checkout', '-qb', 'side', initial)
vim.fn.writefile({ 'SIDE' }, root .. '/side.txt'); commit('side')
git('checkout', '-q', 'main')
git('-c', 'user.name=Commit check', '-c', 'user.email=check@example.invalid',
  '-c', 'commit.gpgsign=false', 'merge', '--no-ff', '-qm', 'merge side', 'side')
local merge = git('rev-parse', 'HEAD')
for i = 1, 51 do commit('padding ' .. i) end
local head = git('rev-parse', 'HEAD')
local index = vim.fn.readblob(root .. '/.git/index')
vim.fn.writefile({ 'DIRTY' }, root .. '/sample.txt')
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE', '--cmd',
  "lua vim.api.nvim_create_autocmd('VimEnter',{once=true,callback=function() require('neo-tree').ensure_config().filesystem.use_libuv_file_watcher=false end})" },
  { rpc = true, cwd = root, env = { NVIM_UI = 'auto', TESSERA_NVIM_REVIEW = 'plannotator' } })
local timer = vim.uv.new_timer()
local child_pid = vim.fn.jobpid(child)
timer:start(45000, 0, function() vim.uv.kill(child_pid, 9) end)
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function wait(code, ...)
  local args = { ... }
  assert(vim.wait(7000, function() local v = lua(code, unpack(args)); return v ~= vim.NIL and v end, 20), code)
end
local function choose(label)
  wait('return AgentLayout.popup and AgentLayout.popup.title==...', label == 'Commits' and 'Changes' or 'Commits')
  lua([[local label=...; local p=AgentLayout.popup
    for i,e in ipairs(p.entries) do if e.label==label or e.label:sub(1,#label)==label then
      AgentLayout.select_menu((i-1)*p.card_height+1);return end end
    error('Missing choice: '..label)]], label)
end
local function open_commit(hash)
  lua('AgentUI.change_mode()'); choose('Commits'); choose('Older commits'); choose(hash:sub(1,7))
end
local ok, err = pcall(function()
  rpc('nvim_ui_attach', 180, 40, { rgb = true })
  lua('AgentUI.open_file(...,true);AgentUI.diff()', root .. '/sample.txt')
  wait("local v=require('diffview.lib').get_current_view();return v and v.cur_entry and v.cur_layout.b:is_file_open() and v.cur_layout.a:is_file_open()")
  assert(lua("return AgentUI.tabline():find('AgentUI.change_mode',1,true)~=nil"), 'No Changes mode control')
  open_commit(selected)
  wait([[local v=require('diffview.lib').get_current_view();local parent,hash=...
    return v and v.left.commit==parent and v.right.commit==hash and v.cur_layout.b:is_file_open()
      and vim.api.nvim_buf_get_lines(v.cur_layout.b.file.bufnr,0,1,false)[1]=='SELECTED']], initial, selected)
  lua([[local root,parent,hash=...;require('browser_review').open=function(r,revisions)
    assert(r==root and revisions[1]==hash and revisions[2]==parent);reviewed=true end
    AgentUI.browser_review()]], root, initial, selected)
  assert(lua('return reviewed'), 'Review lost the selected commit')
  -- A root commit compares against the empty tree, including all added files.
  open_commit(initial)
  wait([[local v=require('diffview.lib').get_current_view();return v and v.right.commit==...
    and v.cur_layout.b:is_file_open() and vim.api.nvim_buf_get_lines(v.cur_layout.b.file.bufnr,0,1,false)[1]=='INITIAL']], initial)
  local root_left = lua("return require('diffview.lib').get_current_view().left.commit")
  assert(root_left ~= initial and #root_left >= 40)
  -- Merge commits use the first parent, keeping inherited main changes out.
  open_commit(merge)
  wait([[local v=require('diffview.lib').get_current_view();local parent,hash=...
    return v and v.left.commit==parent and v.right.commit==hash and v.cur_entry
      and v.cur_entry.path=='side.txt' and v.cur_layout.b:is_file_open()]], selected, merge)
  -- An empty commit must still let the person switch to another mode.
  lua('AgentUI.commits()')
  choose(head:sub(1,7))
  wait("local v=require('diffview.lib').get_current_view();return v and v.nulled")
  lua('AgentUI.change_mode()')
  wait("return AgentLayout.popup and AgentLayout.popup.title=='Changes'")
  lua('AgentLayout.dismiss(false)')
  open_commit(merge)
  wait("local v=require('diffview.lib').get_current_view();return v and v.right.commit==... and v.cur_entry and v.cur_layout.b:is_file_open()", merge)
  lua("AgentLayout.set_mode('mobile')")
  rpc('nvim_ui_try_resize', 40, 24)
  wait("return AgentLayout.state().kind=='compare'")
  local point = lua([[local s=AgentLayout.state();for _,c in ipairs(s.controls) do
    if c.key=='change_mode' then assert(c.label=='Mode');local p=vim.api.nvim_win_get_position(s.toolbar)
      return {p[1]+2,p[2]+c.first} end end;error('Mode is not visible')]])
  rpc('nvim_input_mouse', 'left', 'press', '', 0, point[1], point[2])
  rpc('nvim_input_mouse', 'left', 'release', '', 0, point[1], point[2])
  choose('Commits'); choose('Older commits'); choose(selected:sub(1,7))
  wait([[local s=AgentLayout.state();return s.kind=='compare' and s.review.title:match('^Commit ')
    and table.concat(vim.api.nvim_buf_get_lines(s.patch,0,-1,false),'\n'):find('+SELECTED',1,true)]])
  rpc('nvim_ui_try_resize', 24, 24)
  lua("AgentLayout.menu('general')")
  assert(lua([[local modes,commits=false,false;for _,e in ipairs(AgentLayout.popup.entries) do
    modes=modes or e.action==AgentUI.change_mode;commits=commits or e.action==AgentUI.commits end
    return modes and commits and AgentLayout.popup.card_height==3]]), 'Narrow phone lacks mode/commits or large targets')
  lua('AgentLayout.dismiss(false)')
  assert(git('rev-parse', 'HEAD') == head)
  assert(vim.deep_equal(index, vim.fn.readblob(root .. '/.git/index')), 'Real index changed')
  assert(vim.fn.readfile(root .. '/sample.txt')[1] == 'DIRTY', 'Working tree changed')
end)
if not ok then pcall(function() print(lua("return vim.api.nvim_exec2('messages',{output=true}).output")) end) end
timer:stop(); timer:close()
pcall(rpc, 'nvim_command', 'qa!'); vim.fn.jobstop(child); vim.fn.delete(root, 'rf')
assert(ok, vim.inspect(err))
print('PASS: Changes modes, paged commits, root and merge endpoints, exact Review context, phone controls and unchanged Git state')
