-- Editor notes: desktop files, Diffview sides, phone patch mapping and Notes UI.
local root = vim.fn.tempname()
vim.fn.mkdir(root .. '/bin', 'p')
local list_file, input_file, send_file, log_file = root .. '/list.json', root .. '/input.json', root .. '/send.json', root .. '/calls.log'
vim.fn.writefile({ vim.json.encode({
  version = 1, worktree = root,
  recipient = { host = 'codex', session = '12345678-session' },
  drafts = { { id = 'draft-1', path = 'file.txt', side = 'new', line_start = 2, line_end = 2,
    excerpt = 'NEW', text = 'Rename this', revision = { kind = 'file', label = 'Working tree',
      right = { source = 'working' } }, selected = true, status = 'draft', changed = false } },
  pending = {},
}) }, list_file)
vim.fn.writefile({ '#!/usr/bin/python3', 'import json,os,sys',
  'a=sys.argv[1:];open(os.environ["NOTE_LOG"],"a").write(json.dumps(a)+"\\n")',
  'if a[:2]==["note","list"]:print(open(os.environ["NOTE_LIST"]).read())',
  'elif a[:2]==["note","add"]:open(os.environ["NOTE_INPUT"],"w").write(sys.stdin.read());print(json.dumps({"draft":{"id":"new"}}))',
  'elif a[:2]==["note","update"]:print(json.dumps({"draft":{}}))',
  'elif a[:2]==["note","send"]:open(os.environ["NOTE_SEND"],"w").write(sys.stdin.read());print(json.dumps({"status":"accepted","count":1}))',
  'elif a[:2]==["note","retry"]:print(json.dumps({"status":"accepted","count":1}))',
  'else:print(json.dumps({"status":"empty"}))' }, root .. '/bin/pln')
vim.uv.fs_chmod(root .. '/bin/pln', 493)
local function git(...)
  local cmd = { 'git', '-C', root }; vim.list_extend(cmd, { ... })
  local result = vim.system(cmd, { text = true }):wait()
  assert(result.code == 0, result.stderr); return vim.trim(result.stdout)
end
git('init', '-qb', 'main')
vim.fn.writefile({ 'bin/', 'list.json', 'input.json', 'calls.log' }, root .. '/.gitignore')
vim.fn.writefile({ 'BASE', 'second', 'third', 'fourth' }, root .. '/file.txt'); git('add', '.')
git('-c', 'user.name=Check', '-c', 'user.email=test@example.invalid', '-c', 'commit.gpgsign=false', 'commit', '-qm', 'base')
vim.fn.writefile({ 'BASE', 'NEW', 'third', 'fourth' }, root .. '/file.txt')
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE' }, {
  rpc = true, cwd = root, env = { NVIM_UI = 'desktop', TESSERA_NVIM_REVIEW = 'none',
    NOTE_LIST = list_file, NOTE_INPUT = input_file, NOTE_SEND = send_file, NOTE_LOG = log_file,
    PATH = root .. '/bin:' .. vim.env.PATH },
})
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function wait(code, ...)
  local args = { ... }
  assert(vim.wait(12000, function() local value = lua(code, unpack(args)); return value ~= vim.NIL and value end, 30), code)
end
local function wait_json(path)
  assert(vim.wait(12000, function()
    if vim.fn.filereadable(path) ~= 1 then return false end
    local ok, value = pcall(vim.json.decode, table.concat(vim.fn.readfile(path), '\n'))
    return ok and type(value) == 'table'
  end, 20), 'No complete JSON at ' .. path)
  return vim.json.decode(table.concat(vim.fn.readfile(path), '\n'))
end
local function calls()
  if vim.fn.filereadable(log_file) == 0 then return {} end
  local rows = {}
  for _, line in ipairs(vim.fn.readfile(log_file)) do rows[#rows + 1] = vim.json.decode(line) end
  return rows
end
local ok, err = pcall(function()
  rpc('nvim_ui_attach', 220, 45, { rgb = true })
  lua('AgentUI.open_file(...,true)', root .. '/file.txt')
  wait("return vim.api.nvim_buf_get_name(0):match('file.txt$')~=nil")
  lua('vim.api.nvim_win_set_cursor(0,{2,0})')
  rpc('nvim_exec_lua','TesseraNotes.compose()',{})
  wait('return TesseraNotes.form~=nil')
  wait("return vim.api.nvim_get_current_win()==TesseraNotes.form.text_win and vim.fn.mode()=='i'")
  assert(lua('return vim.api.nvim_get_current_win()') == lua('return TesseraNotes.form.text_win'))
  assert(lua('return vim.fn.mode()') == 'i', 'note form did not focus insert mode')
  assert(lua('return TesseraNotes.form.context.side') == 'new')
  assert(lua('return TesseraNotes.form.context.excerpt') == 'NEW')
  assert(lua('return TesseraNotes.form.context.line_start') == 2)
  lua('vim.api.nvim_buf_set_lines(TesseraNotes.form.text_buf,0,-1,false,{"Please","rename"})')
  lua('TesseraNotes.save()')
  local payload = wait_json(input_file)
  assert(payload.path == 'file.txt' and payload.side == 'new', vim.inspect(payload))
  assert(payload.line_start == 2 and payload.line_end == 2, vim.inspect(payload))
  assert(payload.excerpt == 'NEW', vim.inspect(payload))
  assert(payload.text == 'Please\nrename', vim.inspect(payload))
  assert(payload.revision.kind == 'file' and payload.revision.right.source == 'working')
  lua('TesseraNotes.send_selected()')
  wait('return AgentLayout.popup~=nil')
  assert(lua('return AgentLayout.popup.title'):find('Send 1 of 1', 1, true), 'quick send confirmation missing')
  local card = lua('return AgentLayout.popup.card_height')
  lua('AgentLayout.select_menu(...)', card + 1)
  vim.wait(200, function() return false end)
  wait('return AgentLayout.popup~=nil')
  card = lua('return AgentLayout.popup.card_height')
  lua('AgentLayout.select_menu(...)', card + 1)
  local quick = wait_json(send_file)
  assert(quick.ids[1] == 'draft-1', vim.inspect(quick))
  wait('return AgentLayout.popup~=nil')
  lua('AgentLayout.dismiss(false)')

  lua('AgentUI.diff()')
  wait([[local v=require('diffview.lib').get_current_view();return v and v.cur_entry and v.cur_entry.path=='file.txt' and v.cur_layout.b and v.cur_layout.b:is_file_open() and vim.api.nvim_buf_line_count(v.cur_layout.b.file.bufnr)>=4]])
  lua([[local v=require('diffview.lib').get_current_view();vim.api.nvim_set_current_win(v.cur_layout.b.id);vim.api.nvim_win_set_cursor(v.cur_layout.b.id,{2,0});TesseraNotes.compose()]])
  wait('return TesseraNotes.form~=nil')
  assert(lua('return TesseraNotes.form.context.side') == 'new')
  assert(lua('return TesseraNotes.form.context.excerpt') == 'NEW')
  assert(lua('return TesseraNotes.form.context.revision.kind') == 'working')
  assert(lua('return TesseraNotes.form.context.revision.left.source') == 'index')
  lua('TesseraNotes.close()')
  wait([[local v=require('diffview.lib').get_current_view();return vim.api.nvim_buf_line_count(v.cur_layout.a.file.bufnr)>=4]])
  lua([[local v=require('diffview.lib').get_current_view();vim.api.nvim_set_current_win(v.cur_layout.a.id);vim.api.nvim_win_set_cursor(v.cur_layout.a.id,{2,0});TesseraNotes.compose()]])
  wait('return TesseraNotes.form~=nil')
  assert(lua('return TesseraNotes.form.context.side') == 'old')
  assert(lua('return TesseraNotes.form.context.excerpt') == 'second')
  lua('TesseraNotes.close()')

  lua("AgentLayout.set_mode('mobile')")
  wait("return AgentLayout.state().kind=='working' or AgentLayout.state().kind=='editor'")
  lua('AgentUI.diff()')
  wait([[local s=AgentLayout.state();if not s.patch or not vim.api.nvim_buf_is_valid(s.patch) then return false end
    for _,line in ipairs(vim.api.nvim_buf_get_lines(s.patch,0,-1,false)) do if line:find('^%+NEW',1) then return true end end]])
  lua([[local s=AgentLayout.state();for i,line in ipairs(vim.api.nvim_buf_get_lines(s.patch,0,-1,false)) do
    if line:find('^%+NEW',1) then vim.api.nvim_set_current_buf(s.patch);vim.api.nvim_win_set_cursor(0,{i,0});break end end
    TesseraNotes.compose()]])
  wait('return TesseraNotes.form~=nil')
  assert(lua('return TesseraNotes.form.context.side') == 'new')
  assert(lua('return TesseraNotes.form.context.excerpt') == 'NEW')
  assert(lua('return TesseraNotes.form.context.line_start') == 2)
  assert(lua([[return vim.api.nvim_win_get_width(TesseraNotes.form.text_win)]]) == lua('return vim.o.columns'))
  lua('TesseraNotes.close()')

  vim.fn.delete(send_file)
  lua('TesseraNotes.list()')
  wait('return AgentLayout.popup~=nil')
  assert(lua([[for _,e in ipairs(AgentLayout.popup.entries) do if e.label=='Send 1' then return true end end;return false]]),
    'Send action missing')
  assert(lua('return AgentLayout.popup.title'):find('12345678', 1, true), 'Recipient missing from Notes')
  assert(lua([[for _,e in ipairs(AgentLayout.popup.entries) do if e.label:find('Rename this',1,true) then return true end end;return false]]))
  local send_index = lua([[for i,e in ipairs(AgentLayout.popup.entries) do if e.label=='Send 1' then return i end end]])
  local card = lua('return AgentLayout.popup.card_height')
  lua('AgentLayout.select_menu(...)', (send_index - 1) * card + 1)
  vim.wait(200, function() return false end)
  wait('return AgentLayout.popup~=nil')
  card = lua('return AgentLayout.popup.card_height')
  lua('AgentLayout.select_menu(...)', card + 1)
  local sent = wait_json(send_file)
  assert(sent.ids[1] == 'draft-1', vim.inspect(sent))
  lua('AgentLayout.dismiss(false)')
  assert(#calls() > 0)
end)
pcall(rpc, 'nvim_command', 'qa!')
vim.fn.jobwait({ child }, 3000)
vim.fn.delete(root, 'rf')
assert(ok, err)
print('PASS: note form source/range, save payload, Diffview old/new anchors, phone patch mapping, Notes recipient and Send action')