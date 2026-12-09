-- Empty Review explains the flow before offering a comparison.
local root = vim.fn.tempname(); vim.fn.mkdir(root .. '/bin', 'p')
vim.fn.writefile({ '#!/usr/bin/python3', 'import json,sys',
  'if sys.argv[1:]==["--help"]: print("agent --clear")',
  'elif sys.argv[1:]==["agent","--json"]: print(json.dumps({"current":None,"agents":[]}))',
  'else: raise SystemExit(0)' }, root .. '/bin/pln')
vim.uv.fs_chmod(root .. '/bin/pln', 493)
local function git(...)
  local cmd = { 'git', '-C', root }; vim.list_extend(cmd, { ... })
  local result = vim.system(cmd, { text = true }):wait(); assert(result.code == 0, result.stderr)
end
git('init', '-qb', 'main')
vim.fn.writefile({ 'clean' }, root .. '/file.txt'); git('add', '.')
git('-c', 'user.name=Check', '-c', 'user.email=test@example.invalid', '-c', 'commit.gpgsign=false', 'commit', '-qm', 'base')
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE' }, {
  rpc = true, cwd = root, env = { NVIM_UI = 'desktop', TESSERA_NVIM_REVIEW = 'plannotator', PATH = root .. '/bin:' .. vim.env.PATH },
})
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function wait(code, ...)
  local args = { ... }
  assert(vim.wait(10000, function() local value = lua(code, unpack(args)); return value ~= vim.NIL and value end, 30), code)
end
local ok, err = pcall(function()
  rpc('nvim_ui_attach', 100, 40, { rgb = true })
  lua('AgentUI.open_file(...,true)', root .. '/file.txt')
  wait("return vim.api.nvim_buf_get_name(0):match('file.txt$')~=nil")
  lua('AgentUI.browser_review()')
  wait('return require("review_welcome").state~=nil')
  local body = lua([[return table.concat(vim.api.nvim_buf_get_lines(require('review_welcome').state.body_buf,0,-1,false),'\n')]])
  assert(body:find('Review · no changes', 1, true), body)
  assert(body:find('1  Edit and save', 1, true), body)
  assert(body:find('2  Choose Working', 1, true), body)
  assert(body:find('4  Press Send Feedback', 1, true), body)
  assert(lua([[return vim.api.nvim_win_get_height(require('review_welcome').state.footer_win)]]) == 3)
  lua('require("review_welcome").close()')
  wait('return require("review_welcome").state==nil')
  lua("AgentLayout.set_mode('mobile')")
  wait("return AgentLayout.active()")
  lua('AgentUI.browser_review()')
  wait('return require("review_welcome").state~=nil')
  assert(lua([[return vim.api.nvim_win_get_width(require('review_welcome').state.body_win)]]) == lua('return vim.o.columns'))
  lua('require("review_welcome").close()')
end)
pcall(rpc, 'nvim_command', 'qa!'); vim.fn.jobwait({ child }, 3000); vim.fn.delete(root, 'rf'); assert(ok, err)
print('PASS: empty Review explains the flow, keeps large footer targets and uses the full phone width')