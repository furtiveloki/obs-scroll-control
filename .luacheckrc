-- OBS runs Lua scripts with LuaJIT
std = "luajit"
max_line_length = 120

-- The functions OBS calls in a script
globals = { "script_description", "script_load", "script_save" }

-- OBS provides this to scripts
read_globals = { "obslua" }

-- The tests provide a stand-in for it
files["tests"] = { globals = { "obslua" } }
