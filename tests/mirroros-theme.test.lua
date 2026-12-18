vim.opt.runtimepath:prepend(vim.fn.getcwd())
local real_uv, real_system, real_state = vim.uv, vim.system, vim.env.XDG_STATE_HOME
vim.env.XDG_STATE_HOME = "/tmp/MirrorOS state"
local warnings = {}
local real_notify = vim.notify
vim.notify = function(message) warnings[#warnings + 1] = message end
local contents = "vim.g.mirroros_theme_test = (vim.g.mirroros_theme_test or 0) + 1"
local entries = {}
local themes = "/usr/share/mirroros/themes/"
local resolver = themes .. "resolve-current"
local components = { "/", "/usr", "/usr/share", "/usr/share/mirroros", themes:sub(1, -2), themes .. "default", themes .. "default/neovim.lua" }
for i, component in ipairs(components) do
  entries[component] = { type = i == #components and "file" or "directory", uid = 0, mode = 493, dev = 1, ino = i, size = #contents }
end
local resolver_text = "# resolver fixture"
entries[resolver] = { type = "file", uid = 0, mode = 420, dev = 1, ino = 20, size = #resolver_text }
local fs = {}
function fs.fs_lstat(path) return entries[path], entries[path] and nil or "ENOENT" end
function fs.fs_open(path) return path end
function fs.fs_fstat(fd) return entries[fd] end
function fs.fs_read(fd) return fd == resolver and resolver_text or contents end
function fs.fs_close() end
vim.uv = fs
local resolver_output, resolver_code, resolver_calls = themes .. "default\nshell.toml\n", 0, 0
vim.system = function(argv, opts)
  resolver_calls = resolver_calls + 1
  assert(vim.deep_equal(argv, {
    "/usr/bin/env", "-u", "BASH_ENV", "-u", "ENV", "/usr/bin/bash", "--noprofile", "--norc", resolver, "/", "/tmp/MirrorOS state", "0",
  }))
  assert(opts.text)
  return { wait = function(_, timeout)
    assert(timeout == 2000)
    return { code = resolver_code, stdout = resolver_output }
  end }
end
package.loaded["config.mirroros_theme"] = nil
local theme = require("config.mirroros_theme")
local function reset_file()
  entries[components[#components]] = { type = "file", uid = 0, mode = 420, dev = 1, ino = #components, size = #contents }
end
reset_file()
theme.setup()
theme.setup()
vim.cmd("doautocmd ColorScheme")
assert(vim.g.mirroros_theme_test == 1, "one callback per colorscheme")
vim.cmd("doautocmd ColorScheme")
assert(vim.g.mirroros_theme_test == 2, "colorscheme reload reapplies")
entries[components[#components]] = nil
theme.apply()
assert(#warnings == 0, "missing file must be silent")
reset_file()
entries["/usr/share"].mode = 511
theme.apply()
assert(#warnings == 1 and warnings[1]:match("untrusted"), "writable ancestor must be rejected")
entries["/usr/share"].mode = 493
entries["/usr/share"].uid = 1000
theme.apply()
assert(#warnings == 2, "untrusted owner must be rejected")
entries["/usr/share"].uid = 0
entries[components[#components]].type = "link"
theme.apply()
assert(#warnings == 3, "symlink must be rejected")
reset_file()
local original_fstat = fs.fs_fstat
fs.fs_fstat = function(fd)
  local copy = vim.deepcopy(entries[fd])
  if fd ~= resolver then copy.ino = 99 end
  return copy
end
theme.apply()
assert(#warnings == 4, "replaced file must be rejected")
fs.fs_fstat = original_fstat
contents = "error('broken theme')"
reset_file()
theme.apply()
assert(#warnings == 5 and warnings[5]:match("broken theme"), "runtime error must warn")
contents = "not valid lua !"
reset_file()
theme.apply()
assert(#warnings == 6, "syntax error must warn")
local original_read = fs.fs_read
fs.fs_read = function(fd) return fd == resolver and resolver_text or nil end
theme.apply()
assert(#warnings == 7, "read failure must warn")
fs.fs_read = original_read
assert(vim.g.mirroros_theme_test == 2, "unsafe and broken files must not apply")
contents = "vim.g.mirroros_theme_test = 3"
entries[themes .. "tokyo-night"] = { type = "directory", uid = 0, mode = 493, dev = 1, ino = 21 }
entries[themes .. "tokyo-night/neovim.lua"] = { type = "file", uid = 0, mode = 420, dev = 1, ino = 22, size = #contents }
resolver_output = themes .. "tokyo-night\n"
vim.cmd("doautocmd ColorScheme")
assert(vim.g.mirroros_theme_test == 3 and #warnings == 7, "selected theme must replace the default path")
for _, output in ipairs({ "/tmp/elsewhere\n", themes .. "../default\n", themes .. "tokyo-night\nextra\n" }) do
  resolver_output = output
  theme.apply()
  assert(warnings[#warnings]:match("unexpected theme resolver output"))
end
assert(#warnings == 10)
resolver_output, resolver_code = themes .. "tokyo-night\n", 4
theme.apply()
assert(#warnings == 11 and warnings[11]:match("cannot resolve"))
local calls = resolver_calls
entries[resolver].mode = 438
theme.apply()
assert(#warnings == 12 and resolver_calls == calls, "untrusted resolver must not run")
entries[resolver] = nil
theme.apply()
assert(#warnings == 12 and resolver_calls == calls, "missing resolver must be silent")
vim.uv, vim.system, vim.env.XDG_STATE_HOME = real_uv, real_system, real_state
vim.notify = real_notify
