-- Tests for teleprompter.lua, using a small stand-in for OBS's obslua module.
-- Run from the project folder with LuaJIT: luajit tests/test_teleprompter.lua

local function new_data(values)
    return { values = values or {}, defaults = {}, refs = 0 }
end

local function new_fake_obs()
    local obs = {
        OBS_SOURCE_TYPE_INPUT = 0, OBS_SOURCE_VIDEO = 1, OBS_SOURCE_CUSTOM_DRAW = 8,
        OBS_PATH_FILE = 0, children = {}, hotkeys = {}, acquired = {},
    }
    local function acquire(item)
        item.refs = item.refs + 1
        table.insert(obs.acquired, item)
        return item
    end
    local function release(item) item.refs = item.refs - 1 end
    local function get(fallback)
        return function(data, key)
            local value = data.values[key]
            if value == nil then value = data.defaults[key] end
            if value == nil then value = fallback end
            return value
        end
    end
    local function set(data, key, value) data.values[key] = value end
    local function set_default(data, key, value) data.defaults[key] = value end

    obs.obs_register_source = function(info) obs.info = info end
    obs.obs_data_create = function() return acquire(new_data()) end
    obs.obs_data_release = release
    obs.obs_data_get_string, obs.obs_data_get_int = get(""), get(0)
    obs.obs_data_get_double, obs.obs_data_get_bool = get(0), get(false)
    obs.obs_data_get_obj = function(data, key)
        return acquire(data.values[key] or data.defaults[key] or new_data())
    end
    obs.obs_data_get_json = function(data) return tostring(data.values.face) end
    for _, kind in ipairs({ "string", "int", "double", "bool", "obj" }) do
        obs["obs_data_set_" .. kind] = set
        obs["obs_data_set_default_" .. kind] = set_default
    end
    obs.obs_source_create_private = function(id, _, settings)
        local child = { id = id, settings = settings.values, height = 1000, updates = 0, refs = 0 }
        table.insert(obs.children, child)
        return acquire(child)
    end
    obs.obs_source_release = release
    obs.obs_source_get_height = function(source) return source.height end
    obs.obs_source_get_settings = function(source) return acquire(source.data) end
    obs.obs_source_update = function(source, settings)
        if source.id then
            source.settings, source.updates = settings.values, source.updates + 1
        else
            -- A teleprompter: OBS merges the settings, then calls update().
            for key, value in pairs(settings.values) do source.data.values[key] = value end
            obs.info.update(source.instance, source.data)
        end
    end
    obs.obs_hotkey_register_frontend = function(name, _, callback)
        obs.hotkeys[name] = { press = callback }
        return name
    end
    obs.obs_hotkey_load = function(id, keys) obs.hotkeys[id].keys = keys.values.keys end
    obs.obs_hotkey_save = function(id) return acquire(new_data({ keys = obs.hotkeys[id].keys })) end
    obs.obs_data_get_array = function(data, key) return acquire(new_data({ keys = data.values[key] })) end
    obs.obs_data_set_array = function(data, key, array) data.values[key] = array.values.keys end
    obs.obs_data_array_release = release
    obs.obs_enter_graphics = function() end
    obs.obs_leave_graphics = function() end
    return obs
end

local function setup(values)
    local obs = new_fake_obs()
    _G.obslua = obs
    dofile("teleprompter.lua")
    script_load(new_data())
    local data = new_data(values)
    obs.info.get_defaults(data)
    local source = { data = data }
    source.instance = obs.info.create(data, source)
    local prompter = source.instance
    return {
        obs = obs, prompter = prompter, source = source, child = obs.children[1], label = obs.children[2],
        tick = function(seconds) obs.info.video_tick(prompter, seconds) end,
        press = function(name) obs.hotkeys[name].press(true) end,
        change = function(new) obs.obs_source_update(source, new_data(new)) end,
        close = function()
            obs.info.destroy(prompter)
            for _, item in ipairs(obs.acquired) do assert(item.refs == 0, "an OBS reference was not released") end
        end,
    }
end

local function equal(actual, expected)
    if actual ~= expected then
        error(("expected %s, got %s"):format(tostring(expected), tostring(actual)), 2)
    end
end

local tests = {
    { "scrolls at the set speed", function()
        local t = setup({ speed = 50 })
        t.tick(2)
        equal(t.prompter.offset, 100)
        t.close()
    end },
    { "scrolls at 100 pixels a second by default", function()
        local t = setup()
        t.tick(1)
        equal(t.prompter.offset, 100)
        t.close()
    end },
    { "pausing keeps your place", function()
        local t = setup({ speed = 50 })
        t.tick(2)
        t.press("teleprompter_toggle")
        t.tick(2)
        equal(t.prompter.offset, 100)
        equal(t.source.data.values.paused, true)
        t.press("teleprompter_toggle")
        t.tick(1)
        equal(t.prompter.offset, 150)
        t.close()
    end },
    { "hotkeys change the speed setting, never below 0 or above 1000", function()
        local t = setup({ speed = 10 })
        t.press("teleprompter_faster")
        equal(t.source.data.values.speed, 20)
        for _ = 1, 3 do t.press("teleprompter_slower") end
        equal(t.source.data.values.speed, 0)
        t.change({ speed = 995 })
        t.press("teleprompter_faster")
        equal(t.source.data.values.speed, 1000)
        t.close()
    end },
    { "out of range speeds from outside are limited", function()
        local t = setup({ speed = -50 })
        t.tick(1)
        equal(t.prompter.offset, 0)
        t.change({ speed = 1e9 })
        t.tick(0.5)
        equal(t.prompter.offset, 500)
        t.close()
    end },
    { "returns to the top, scrolling or paused", function()
        local t = setup({ speed = 50 })
        t.tick(2)
        t.press("teleprompter_top")
        equal(t.prompter.offset, 0)
        t.tick(1)
        equal(t.prompter.offset, 50)
        t.close()
    end },
    { "loops back to the start", function()
        local t = setup({ speed = 600, loop = true })
        t.tick(2)
        equal(t.prompter.offset, 200)
        t.close()
    end },
    { "stops at the end when not looping", function()
        local t = setup({ speed = 600, loop = false })
        t.tick(2)
        equal(t.prompter.offset, 1000)
        t.close()
    end },
    { "copes with no text", function()
        local t = setup({ speed = 50 })
        t.child.height = 0
        t.tick(1)
        equal(t.prompter.offset, 0)
        t.close()
    end },
    { "gives the file to OBS's text source", function()
        local t = setup({ file = "words.txt", width = 800 })
        equal(t.child.settings.from_file, true)
        equal(t.child.settings.text_file, "words.txt")
        equal(t.child.settings.custom_width, 800)
        equal(t.child.settings.word_wrap, true)
        t.close()
    end },
    { "changing the speed doesn't reload the text", function()
        local t = setup({ file = "words.txt" })
        t.press("teleprompter_faster")
        equal(t.child.updates, 0)
        t.close()
    end },
    { "choosing another file reloads the text from the top", function()
        local t = setup({ file = "words.txt" })
        t.tick(1)
        t.change({ file = "other.txt" })
        equal(t.child.updates, 1)
        equal(t.child.settings.text_file, "other.txt")
        equal(t.prompter.offset, 0)
        t.close()
    end },
    { "the overlay shows the speed and follows changes to it", function()
        local t = setup({ speed = 50 })
        equal(t.prompter.show_speed, true)
        equal(t.label.settings.text, "50 px/s")
        t.press("teleprompter_faster")
        equal(t.label.settings.text, "60 px/s")
        t.change({ speed = 1e9 })
        equal(t.label.settings.text, "1000 px/s")
        t.close()
    end },
    { "the overlay is only redrawn when it changes", function()
        local t = setup({ speed = 50 })
        t.press("teleprompter_toggle")
        equal(t.label.updates, 0)
        t.close()
    end },
    { "a hotkey turns the overlay off and on", function()
        local t = setup()
        t.press("teleprompter_show_speed")
        equal(t.prompter.show_speed, false)
        equal(t.source.data.values.show_speed, false)
        t.press("teleprompter_show_speed")
        equal(t.prompter.show_speed, true)
        t.close()
    end },
    { "the background is transparent by default", function()
        local t = setup({ background_color = 0xFF0000FF })
        equal(table.concat(t.prompter.background, " "), "0 0 0 0")
        t.close()
    end },
    { "the background uses the chosen colour and opacity", function()
        -- OBS stores colours as alpha, blue, green, red
        local t = setup({ background = true, background_color = 0xFF0033FF })
        equal(table.concat(t.prompter.background, " "), "1 0.2 0 1")
        t.change({ background_opacity = 50 })
        equal(table.concat(t.prompter.background, " "), "0.5 0.1 0 0.5")
        t.change({ background = false })
        equal(table.concat(t.prompter.background, " "), "0 0 0 0")
        t.close()
    end },
    { "out of range opacities from outside are limited", function()
        local t = setup({ background = true, background_color = 0xFFFFFFFF, background_opacity = 500 })
        equal(table.concat(t.prompter.background, " "), "1 1 1 1")
        t.change({ background_opacity = -5 })
        equal(table.concat(t.prompter.background, " "), "0 0 0 0")
        t.close()
    end },
    { "releasing a hotkey does nothing", function()
        local t = setup({ speed = 50 })
        for _, hotkey in pairs(t.obs.hotkeys) do hotkey.press(false) end
        t.tick(1)
        equal(t.prompter.offset, 50)
        t.close()
    end },
    { "hotkeys do nothing once the source is removed", function()
        local t = setup()
        t.close()
        for name in pairs(t.obs.hotkeys) do t.press(name) end
    end },
    { "keeps the hotkeys' keys", function()
        local t = setup()
        local saved = { teleprompter_toggle = "A", teleprompter_faster = "B",
            teleprompter_slower = "C", teleprompter_top = "D", teleprompter_show_speed = "E" }
        script_load(new_data(saved))
        local settings = new_data()
        script_save(settings)
        for name, keys in pairs(saved) do equal(settings.values[name], keys) end
        t.close()
    end },
}

local failed = 0
for _, test in ipairs(tests) do
    local ok, message = pcall(test[2])
    if not ok then
        failed = failed + 1
        print("FAIL: " .. test[1] .. "\n  " .. tostring(message))
    end
end
print(("%d tests, %d failed"):format(#tests, failed))
if failed > 0 then error("tests failed", 0) end
