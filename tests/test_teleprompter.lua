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
    obs.obs_data_get_default_int = function(data, key) return data.defaults[key] or 0 end
    obs.obs_data_has_user_value = function(data, key) return data.values[key] ~= nil end
    obs.obs_data_unset_user_value = function(data, key) data.values[key] = nil end
    -- Properties are all recorded in one table, by name
    obs.obs_properties_create = function() return {} end
    for _, kind in ipairs({ "path", "font", "color", "int", "int_slider", "float_slider", "bool", "group" }) do
        obs["obs_properties_add_" .. kind] = function(_, name)
            obs.properties[name] = {}
            return obs.properties[name]
        end
    end
    obs.properties = {}
    obs.obs_properties_add_button = function(_, name, _, callback) obs.properties[name] = { click = callback } end
    obs.obs_property_set_modified_callback = function(property, callback) property.modified = callback end
    obs.obs_enter_graphics = function() end
    obs.obs_leave_graphics = function() end
    -- Drawing: record where each source is drawn, and ignore the rest
    obs.drawn = {}
    obs.obs_source_get_width = function() return 120 end
    obs.gs_matrix_translate3f = function(x, y) obs.position = { x, y } end
    obs.obs_source_video_render = function(source) obs.drawn[source] = obs.position end
    obs.gs_texrender_begin = function() return true end
    for _, name in ipairs({ "gs_texrender_create", "gs_texrender_reset", "gs_texrender_end",
        "gs_texrender_get_texture", "gs_texrender_destroy", "gs_blend_state_push", "gs_blend_state_pop",
        "gs_blend_function_separate", "gs_clear", "gs_ortho", "gs_matrix_push", "gs_matrix_pop",
        "gs_matrix_scale3f", "vec4", "vec4_set" }) do
        obs[name] = function() end
    end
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
    { "jumps back three lines, scrolling or paused", function()
        local t = setup({ speed = 500, font = new_data({ face = "Verdana", size = 50 }) })
        t.tick(1)
        t.press("teleprompter_back")
        equal(t.prompter.offset, 350)
        t.press("teleprompter_toggle")
        t.press("teleprompter_back")
        equal(t.prompter.offset, 200)
        equal(t.source.data.values.paused, true)
        t.close()
    end },
    { "jumping back stops at the top", function()
        local t = setup({ speed = 100 })
        t.tick(1)
        t.press("teleprompter_back")
        equal(t.prompter.offset, 0)
        t.close()
    end },
    { "scrolls by hand when the scroll_by total changes, even when paused", function()
        local t = setup({ paused = true, font = new_data({ face = "Verdana", size = 50 }) })
        t.change({ scroll_by = 4 })
        equal(t.prompter.offset, 200)
        t.change({ scroll_by = 2.5 })
        equal(t.prompter.offset, 125)
        t.change({ speed = 20 })
        equal(t.prompter.offset, 125)
        t.close()
    end },
    { "a saved scroll_by total doesn't move the text when OBS starts", function()
        local t = setup({ paused = true, scroll_by = 10, font = new_data({ face = "Verdana", size = 50 }) })
        t.change({ show_speed = false })
        equal(t.prompter.offset, 0)
        t.change({ scroll_by = 11 })
        equal(t.prompter.offset, 50)
        t.close()
    end },
    { "resetting to the defaults doesn't scroll the text", function()
        local t = setup({ paused = true, scroll_by = 10, font = new_data({ face = "Verdana", size = 50 }) })
        t.change({ scroll_by = 14 })
        t.source.data.values.scroll_by = nil
        t.change({})
        equal(t.prompter.offset, 200)
        t.change({ scroll_by = 1 })
        equal(t.prompter.offset, 250)
        t.close()
    end },
    { "scrolling by hand stops at the top", function()
        local t = setup({ paused = true })
        t.change({ scroll_by = -5 })
        equal(t.prompter.offset, 0)
        t.change({ scroll_by = -4 })
        equal(t.prompter.offset, 72)
        t.close()
    end },
    { "scrolling by hand past the end loops or stops, as set", function()
        local t = setup({ paused = true, loop = true, font = new_data({ face = "Verdana", size = 50 }) })
        t.change({ scroll_by = 22 })
        equal(t.prompter.offset, 100)
        t.change({ loop = false, scroll_by = 99 })
        equal(t.prompter.offset, 1000)
        t.close()
    end },
    { "a new file starts at the top, even if scrolled by hand at the same time", function()
        local t = setup({ paused = true, file = "a.txt" })
        t.change({ file = "b.txt", scroll_by = 3 })
        equal(t.prompter.offset, 0)
        t.close()
    end },
    { "huge scroll_by totals don't break scrolling", function()
        local t = setup({ speed = 50 })
        for _, total in ipairs({ 1e308, -1e308, math.huge, -math.huge, 0 / 0 }) do
            t.change({ scroll_by = total })
            t.tick(1)
            assert(t.prompter.offset >= 0 and t.prompter.offset <= 1000, "the text position was lost")
        end
        t.press("teleprompter_top")
        t.tick(1)
        equal(t.prompter.offset, 50)
        t.close()
    end },
    { "out of range font sizes from outside don't break scrolling by hand", function()
        -- Each size, and how far one line should move the text
        for _, case in ipairs({ { -50, 1 }, { 0, 1 }, { 1, 1 }, { 4096, 4096 }, { 4097, 4096 }, { 2e9, 4096 } }) do
            local t = setup({ paused = true, font = new_data({ face = "Verdana", size = case[1] }) })
            t.child.height = 100000
            t.change({ scroll_by = 5 })
            equal(t.prompter.offset, 5 * case[2])
            t.press("teleprompter_back")
            equal(t.prompter.offset, 2 * case[2])
            t.close()
        end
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
        local t = setup({ file = "words.txt", width = 800, margin = 0 })
        equal(t.child.settings.from_file, true)
        equal(t.child.settings.text_file, "words.txt")
        equal(t.child.settings.custom_width, 800)
        equal(t.child.settings.word_wrap, true)
        t.close()
    end },
    { "doesn't ask OBS to open a file until one is chosen", function()
        local t = setup()
        equal(t.child.settings.from_file, false)
        t.change({ file = "C:/script.txt" })
        equal(t.child.settings.from_file, true)
        equal(t.child.settings.text_file, "C:/script.txt")
        t.change({ file = "" })
        equal(t.child.settings.from_file, false)
        equal(t.child.settings.text, " ")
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
    { "the overlay's box is solid and contrasts with the text", function()
        local t = setup({ color = 0xFFFFFFFF })
        local box = t.obs.children[3]
        equal(box.settings.color, 0xFF141414)
        t.change({ color = 0xFF000000 })
        equal(box.settings.color, 0xFFEBEBEB)
        t.close()
    end },
    { "the overlay sits in the bottom right corner, away from the line being read", function()
        local t = setup({ width = 800, height = 600 })
        local box = t.obs.children[3]
        t.label.height = 40
        t.obs.info.video_render(t.prompter)
        -- The box is the size of the label, 120 by 40, plus 10 of padding on each side
        equal(table.concat(t.obs.drawn[box], " "), "660 540")
        equal(table.concat(t.obs.drawn[t.label], " "), "670 550")
        t.close()
    end },
    { "a hidden overlay isn't drawn", function()
        local t = setup({ show_speed = false })
        t.obs.info.video_render(t.prompter)
        equal(t.obs.drawn[t.label], nil)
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
    { "the margin narrows the text on both sides", function()
        local t = setup({ width = 800, margin = 50 })
        equal(t.child.settings.custom_width, 700)
        equal(t.prompter.margin, 50)
        t.change({ margin = 60 })
        equal(t.child.settings.custom_width, 680)
        t.close()
    end },
    { "the margin always leaves room for some text", function()
        local t = setup({ width = 800, margin = 5000 })
        equal(t.child.settings.custom_width, 100)
        t.change({ margin = -50 })
        equal(t.child.settings.custom_width, 800)
        t.close()
    end },
    { "out of range sizes from outside are limited", function()
        local t = setup({ width = -1, height = 1e9 })
        equal(t.prompter.width, 100)
        equal(t.prompter.height, 4096)
        t.close()
    end },
    { "suggests a dark background for light text and a light one for dark text", function()
        local t = setup({ background = true, color = 0xFFFFFFFF })
        equal(t.prompter.background[1] < 0.2, true)
        t.change({ color = 0xFF000000 })
        equal(t.prompter.background[1] > 0.8, true)
        t.close()
    end },
    { "the suggested background is always readable", function()
        local function luminance(rgb)
            local function linear(c) return c <= 0.04045 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4 end
            return 0.2126 * linear(rgb[1]) + 0.7152 * linear(rgb[2]) + 0.0722 * linear(rgb[3])
        end
        local t = setup({ background = true })
        for red = 0, 255, 51 do for green = 0, 255, 51 do for blue = 0, 255, 51 do
            t.change({ color = 0xFF000000 + blue * 65536 + green * 256 + red })
            local a = luminance({ red / 255, green / 255, blue / 255 })
            local b = luminance(t.prompter.background)
            local contrast = (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05)
            -- WCAG asks for at least 3 for large text
            if contrast < 4 then error(("contrast %.2f for %d %d %d"):format(contrast, red, green, blue)) end
        end end end
        t.close()
    end },
    { "a background colour you choose is kept until you ask for the suggestion", function()
        local t = setup({ background = true, color = 0xFFFFFFFF, background_color = 0xFF0000FF })
        t.obs.info.get_properties(t.prompter)
        t.change({ color = 0xFF000000 })
        equal(table.concat(t.prompter.background, " "), "1 0 0 1")
        equal(t.obs.properties.suggest_background.click(), true)
        equal(t.prompter.background[1] > 0.8 and t.prompter.background[2] > 0.8, true)
        t.close()
    end },
    { "the colour picker shows the suggestion as the text colour changes", function()
        local t = setup({ color = 0xFFFFFFFF })
        t.obs.info.get_properties(t.prompter)
        local before = t.source.data.defaults.background_color
        t.source.data.values.color = 0xFF000000
        equal(t.obs.properties.color.modified(nil, nil, t.source.data), true)
        equal(t.source.data.defaults.background_color ~= before, true)
        equal(t.obs.properties.color.modified(nil, nil, t.source.data), false)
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
            teleprompter_slower = "C", teleprompter_top = "D", teleprompter_show_speed = "E",
            teleprompter_back = "F" }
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
