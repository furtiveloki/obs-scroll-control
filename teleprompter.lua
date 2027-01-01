-- Adds a Teleprompter source to OBS: text from a file that scrolls, controlled
-- by hotkeys.
--
-- The speed and paused state are kept in the source's own settings, so other
-- programs can read and change them through OBS's websocket server.

local obs = obslua

local MAX_SPEED = 1000
local SPEED_STEP = 10
local JUMP_BACK_LINES = 3
local MAX_SCROLL_BY = 1e6 -- lines
local MIN_SIZE, MAX_SIZE = 100, 4096 -- FreeType text ignores widths under 100
local TINT = 0.08 -- how much of the text colour goes into a suggested background

-- The speed overlay, in pixels
local LABEL_FONT_SIZE = 32
local LABEL_PADDING = 10
local LABEL_BOX_SIZE = 100 -- the box is drawn at this size, then stretched to fit

local prompters = {} -- every Teleprompter source that currently exists

-- === SCROLLING ===

local function limit(value, lowest, highest)
    return math.max(lowest, math.min(highest, value))
end

local function limit_speed(speed)
    return limit(speed, 0, MAX_SPEED)
end

-- The new scroll position, in pixels from the top of the text
local function advance(offset, distance, text_height, loop)
    if text_height <= 0 then return 0 end
    offset = offset + distance
    if loop then return offset % text_height end
    return math.min(offset, text_height)
end

-- Going back stops at the top, even when the text loops
local function move_by_lines(prompter, lines)
    local distance = math.max(-prompter.offset, lines * prompter.line_height)
    prompter.offset = advance(prompter.offset, distance, obs.obs_source_get_height(prompter.text), prompter.loop)
end

-- === COLOURS ===

-- OBS stores a colour as one number, with red in the lowest byte. These convert
-- it to and from red, green and blue between 0 and 1.
local function split_color(color)
    local function channel(position) return math.floor(color / 256 ^ position) % 256 / 255 end
    return { channel(0), channel(1), channel(2) }
end

local function join_color(rgb)
    local function byte(value) return math.floor(value * 255 + 0.5) end
    return 0xFF000000 + byte(rgb[3]) * 65536 + byte(rgb[2]) * 256 + byte(rgb[1])
end

-- Relative luminance and contrast ratio, as defined by WCAG 2
local function luminance(rgb)
    local function linear(value)
        return value <= 0.04045 and value / 12.92 or ((value + 0.055) / 1.055) ^ 2.4
    end
    return 0.2126 * linear(rgb[1]) + 0.7152 * linear(rgb[2]) + 0.0722 * linear(rgb[3])
end

local function contrast(a, b)
    local light, dark = luminance(a), luminance(b)
    if light < dark then light, dark = dark, light end
    return (light + 0.05) / (dark + 0.05)
end

-- A very dark or very light tint of the text colour, whichever is easier to read
local function suggest_background(text_color)
    local text = split_color(text_color)
    local dark, light = {}, {}
    for i = 1, 3 do
        dark[i] = text[i] * TINT
        light[i] = 1 - TINT + text[i] * TINT
    end
    return join_color(contrast(text, dark) >= contrast(text, light) and dark or light)
end

-- === SOURCE: READING SETTINGS ===

-- OBS's FreeType text source works on Windows, macOS and Linux. It also
-- reloads the file by itself when the file changes.
local function text_settings(settings, width)
    local text = obs.obs_data_create()
    local font = obs.obs_data_get_obj(settings, "font")
    local color = obs.obs_data_get_int(settings, "color")
    local file = obs.obs_data_get_string(settings, "file")
    obs.obs_data_set_obj(text, "font", font)
    obs.obs_data_set_int(text, "color1", color)
    obs.obs_data_set_int(text, "color2", color)
    obs.obs_data_set_int(text, "custom_width", width)
    obs.obs_data_set_bool(text, "word_wrap", true)
    -- Without a file, show a space, because OBS logs a warning if it's asked to
    -- open a file with no name
    obs.obs_data_set_bool(text, "from_file", file ~= "")
    obs.obs_data_set_string(text, "text_file", file)
    obs.obs_data_set_string(text, "text", " ")

    -- Identifies these settings, so the text is only reloaded when they change
    local key = table.concat({
        file, color, width, obs.obs_data_get_json(font),
    }, "\n")
    obs.obs_data_release(font)
    return text, key
end

-- The small overlay that shows the speed, in the same typeface and colour. Like
-- text_settings, this also returns a key that changes when the settings do.
local function label_settings(settings, speed)
    local label = obs.obs_data_create()
    local font = obs.obs_data_get_obj(settings, "font")
    local label_font = obs.obs_data_create()
    local face = obs.obs_data_get_string(font, "face")
    local color = obs.obs_data_get_int(settings, "color")
    local text = ("%.0f px/s"):format(speed)
    obs.obs_data_set_string(label_font, "face", face)
    obs.obs_data_set_int(label_font, "size", LABEL_FONT_SIZE)
    obs.obs_data_set_obj(label, "font", label_font)
    obs.obs_data_set_int(label, "color1", color)
    obs.obs_data_set_int(label, "color2", color)
    obs.obs_data_set_string(label, "text", text)
    obs.obs_data_release(label_font)
    obs.obs_data_release(font)
    return label, table.concat({ text, face, color }, "\n")
end

local function label_box_settings(settings)
    local box = obs.obs_data_create()
    obs.obs_data_set_int(box, "color", suggest_background(obs.obs_data_get_int(settings, "color")))
    obs.obs_data_set_int(box, "width", LABEL_BOX_SIZE)
    obs.obs_data_set_int(box, "height", LABEL_BOX_SIZE)
    return box
end

-- The background's red, green, blue and alpha, from 0 to 1. The colours are
-- multiplied by the alpha, to match how the rest of the texture is blended.
local function read_background(settings)
    if not obs.obs_data_get_bool(settings, "background") then return { 0, 0, 0, 0 } end
    local color
    if obs.obs_data_has_user_value(settings, "background_color") then
        color = obs.obs_data_get_int(settings, "background_color")
    else
        color = suggest_background(obs.obs_data_get_int(settings, "color"))
    end
    local rgb = split_color(color)
    local alpha = limit(obs.obs_data_get_int(settings, "background_opacity"), 0, 100) / 100
    return { rgb[1] * alpha, rgb[2] * alpha, rgb[3] * alpha, alpha }
end

-- Make the colour picker show the suggestion when no background colour has been
-- chosen. Returns whether the suggestion changed.
local function show_suggestion(settings)
    local suggestion = suggest_background(obs.obs_data_get_int(settings, "color"))
    local changed = obs.obs_data_get_default_int(settings, "background_color") ~= suggestion
    obs.obs_data_set_default_int(settings, "background_color", suggestion)
    return changed
end

-- OBS doesn't tell scripts the height of a line, but it's close to the font size.
-- A size of 0 or less would stop scrolling by hand, or reverse it.
local function read_line_height(settings)
    local font = obs.obs_data_get_obj(settings, "font")
    local size = obs.obs_data_get_int(font, "size")
    obs.obs_data_release(font)
    return limit(size, 1, MAX_SIZE)
end

-- How many lines other programs have scrolled by hand in total. It's a running
-- total because OBS can merge several quick changes into one update, which would
-- lose some of them if each change was only the latest step.
local function read_scroll_by(settings)
    local total = obs.obs_data_get_double(settings, "scroll_by")
    if total ~= total then return 0 end -- not a number
    return limit(total, -MAX_SCROLL_BY, MAX_SCROLL_BY)
end

local function scroll_by_hand(prompter, settings)
    local total = read_scroll_by(settings)
    local lines = total - prompter.scroll_by
    prompter.scroll_by = total
    -- The Defaults button clears the total, which isn't a request to scroll
    if lines ~= 0 and obs.obs_data_has_user_value(settings, "scroll_by") then move_by_lines(prompter, lines) end
end

local function read_settings(prompter, settings)
    prompter.speed = limit_speed(obs.obs_data_get_double(settings, "speed"))
    prompter.paused = obs.obs_data_get_bool(settings, "paused")
    prompter.loop = obs.obs_data_get_bool(settings, "loop")
    prompter.width = limit(obs.obs_data_get_int(settings, "width"), MIN_SIZE, MAX_SIZE)
    prompter.height = limit(obs.obs_data_get_int(settings, "height"), MIN_SIZE, MAX_SIZE)
    local widest_margin = math.floor((prompter.width - MIN_SIZE) / 2)
    prompter.margin = limit(obs.obs_data_get_int(settings, "margin"), 0, widest_margin)
    prompter.text_width = prompter.width - 2 * prompter.margin
    prompter.file = obs.obs_data_get_string(settings, "file")
    prompter.show_speed = obs.obs_data_get_bool(settings, "show_speed")
    prompter.background = read_background(settings)
    prompter.line_height = read_line_height(settings)
end

-- === SOURCE: DEFAULTS AND PROPERTIES ===

-- Describes the source to OBS, which calls the functions added to it below:
--   get_defaults: to set the values used for settings the user hasn't changed
--   get_properties: to build the properties window
--   create, destroy: when a Teleprompter source is added or loaded, and removed
--   update: when its settings change, whether by the user, a hotkey or another program
--   video_tick: once a frame, to move the text
--   video_render: whenever the source needs drawing
-- What create returns (the prompter) is passed to the others, except get_defaults.
local info = {
    id = "furtiveloki_teleprompter",
    type = obs.OBS_SOURCE_TYPE_INPUT,
    output_flags = obs.OBS_SOURCE_VIDEO + obs.OBS_SOURCE_CUSTOM_DRAW,
}

info.get_name = function() return "Teleprompter" end

info.get_defaults = function(settings)
    local font = obs.obs_data_create()
    obs.obs_data_set_string(font, "face", "Verdana")
    obs.obs_data_set_string(font, "style", "Regular")
    obs.obs_data_set_int(font, "size", 72)
    obs.obs_data_set_default_obj(settings, "font", font)
    obs.obs_data_release(font)
    obs.obs_data_set_default_int(settings, "color", 0xFFFFFFFF)
    obs.obs_data_set_default_bool(settings, "background", false)
    show_suggestion(settings)
    obs.obs_data_set_default_int(settings, "background_opacity", 100)
    obs.obs_data_set_default_int(settings, "width", 1500)
    obs.obs_data_set_default_int(settings, "height", 600)
    obs.obs_data_set_default_int(settings, "margin", 40)
    obs.obs_data_set_default_double(settings, "speed", 100)
    obs.obs_data_set_default_bool(settings, "loop", true)
    obs.obs_data_set_default_bool(settings, "show_speed", true)
end

-- Go back to the suggested background, which follows the text colour
local function use_suggestion(prompter)
    local settings = obs.obs_source_get_settings(prompter.source)
    obs.obs_data_unset_user_value(settings, "background_color")
    show_suggestion(settings)
    obs.obs_source_update(prompter.source, settings)
    obs.obs_data_release(settings)
    return true -- redraw the properties
end

info.get_properties = function(prompter)
    local settings = obs.obs_source_get_settings(prompter.source)
    show_suggestion(settings)
    obs.obs_data_release(settings)

    local props = obs.obs_properties_create()
    obs.obs_properties_add_path(props, "file", "Text file (UTF-8)", obs.OBS_PATH_FILE, "Text (*.txt)", nil)
    obs.obs_properties_add_font(props, "font", "Font")
    local color = obs.obs_properties_add_color(props, "color", "Text colour")
    obs.obs_property_set_modified_callback(color, function(_, _, new_settings) return show_suggestion(new_settings) end)

    -- A group with its own checkbox: unticked means transparent
    local background = obs.obs_properties_create()
    obs.obs_properties_add_color(background, "background_color", "Colour")
    obs.obs_properties_add_button(background, "suggest_background", "Suggest from text colour",
        function() return use_suggestion(prompter) end)
    obs.obs_properties_add_int_slider(background, "background_opacity", "Opacity (%)", 0, 100, 1)
    obs.obs_properties_add_group(props, "background", "Background", obs.OBS_GROUP_CHECKABLE, background)

    obs.obs_properties_add_int(props, "width", "Width", MIN_SIZE, MAX_SIZE, 1)
    obs.obs_properties_add_int(props, "height", "Height", MIN_SIZE, MAX_SIZE, 1)
    obs.obs_properties_add_int(props, "margin", "Margin (left and right)", 0, (MAX_SIZE - MIN_SIZE) / 2, 1)
    obs.obs_properties_add_float_slider(props, "speed", "Speed (pixels per second)", 0, MAX_SPEED, 1)
    obs.obs_properties_add_bool(props, "loop", "Start again at the end")
    obs.obs_properties_add_bool(props, "paused", "Paused")
    obs.obs_properties_add_bool(props, "show_speed", "Show the speed in the corner")
    return props
end

-- === SOURCE: CREATING AND UPDATING ===

-- A prompter holds everything about one Teleprompter source:
--   source: the OBS source itself
--   offset: the scroll position, in pixels from the top of the text
--   scroll_by: the last running total read from the settings, in lines
--   text, label, label_box: private OBS sources for the text, the speed and its box
--   text_key, label_key: identify the settings last given to text and label
--   texrender: the texture it's drawn into, created the first time it's drawn
-- read_settings adds the rest, which are copies of the user's settings or worked
-- out from them.
info.create = function(settings, source)
    local prompter = { source = source, offset = 0, scroll_by = read_scroll_by(settings) }
    read_settings(prompter, settings)
    local text, key = text_settings(settings, prompter.text_width)
    prompter.text = obs.obs_source_create_private("text_ft2_source_v2", "Teleprompter text", text)
    prompter.text_key = key
    obs.obs_data_release(text)

    local label, label_key = label_settings(settings, prompter.speed)
    prompter.label = obs.obs_source_create_private("text_ft2_source_v2", "Teleprompter speed", label)
    prompter.label_key = label_key
    obs.obs_data_release(label)

    local box = label_box_settings(settings)
    prompter.label_box = obs.obs_source_create_private("color_source_v3", "Teleprompter speed box", box)
    obs.obs_data_release(box)
    prompters[prompter] = true
    return prompter
end

info.destroy = function(prompter)
    prompters[prompter] = nil
    obs.obs_source_release(prompter.text)
    obs.obs_source_release(prompter.label)
    obs.obs_source_release(prompter.label_box)
    if prompter.texrender then
        obs.obs_enter_graphics()
        obs.gs_texrender_destroy(prompter.texrender)
        obs.obs_leave_graphics()
    end
end

info.update = function(prompter, settings)
    local old_file = prompter.file
    read_settings(prompter, settings)
    scroll_by_hand(prompter, settings)
    if prompter.file ~= old_file then prompter.offset = 0 end

    local text, key = text_settings(settings, prompter.text_width)
    if key ~= prompter.text_key then
        obs.obs_source_update(prompter.text, text)
        prompter.text_key = key
    end
    obs.obs_data_release(text)

    local label, label_key = label_settings(settings, prompter.speed)
    if label_key ~= prompter.label_key then
        local box = label_box_settings(settings)
        obs.obs_source_update(prompter.label, label)
        obs.obs_source_update(prompter.label_box, box)
        obs.obs_data_release(box)
        prompter.label_key = label_key
    end
    obs.obs_data_release(label)
end

info.get_width = function(prompter) return prompter.width end
info.get_height = function(prompter) return prompter.height end

-- === SOURCE: MOVING AND DRAWING ===

info.video_tick = function(prompter, seconds)
    local distance = prompter.paused and 0 or prompter.speed * seconds
    prompter.offset = advance(prompter.offset, distance, obs.obs_source_get_height(prompter.text), prompter.loop)
end

local function draw_source(source, x, y, scale_x, scale_y)
    obs.gs_matrix_push()
    obs.gs_matrix_translate3f(x, y, 0)
    obs.gs_matrix_scale3f(scale_x or 1, scale_y or 1, 1)
    obs.obs_source_video_render(source)
    obs.gs_matrix_pop()
end

-- Draw the speed on a solid box in the bottom right corner. People read near the
-- top or middle, so text scrolls clear of the box before they get to it.
local function draw_label(prompter)
    local width = obs.obs_source_get_width(prompter.label)
    local height = obs.obs_source_get_height(prompter.label)
    local box_width, box_height = width + 2 * LABEL_PADDING, height + 2 * LABEL_PADDING
    local x, y = prompter.width - box_width, prompter.height - box_height
    draw_source(prompter.label_box, x, y, box_width / LABEL_BOX_SIZE, box_height / LABEL_BOX_SIZE)
    draw_source(prompter.label, x + LABEL_PADDING, y + LABEL_PADDING)
end

-- Draw only the visible part of the text into a texture. Drawing the whole text
-- would limit its length, because graphics cards limit a texture's height.
local function draw_visible_text(prompter)
    local background = obs.vec4()
    obs.vec4_set(background, unpack(prompter.background))
    obs.gs_clear(obs.GS_CLEAR_COLOR, background, 0, 0)
    obs.gs_ortho(0, prompter.width, 0, prompter.height, -100, 100)

    local text_height = obs.obs_source_get_height(prompter.text)
    local y = -prompter.offset
    draw_source(prompter.text, prompter.margin, y)
    while prompter.loop and text_height > 0 and y + text_height < prompter.height do
        y = y + text_height
        draw_source(prompter.text, prompter.margin, y)
    end
end

info.video_render = function(prompter)
    prompter.texrender = prompter.texrender or obs.gs_texrender_create(obs.GS_RGBA, obs.GS_ZS_NONE)
    obs.gs_texrender_reset(prompter.texrender)

    obs.gs_blend_state_push()
    obs.gs_blend_function_separate(obs.GS_BLEND_SRCALPHA, obs.GS_BLEND_INVSRCALPHA,
        obs.GS_BLEND_ONE, obs.GS_BLEND_INVSRCALPHA)
    if obs.gs_texrender_begin(prompter.texrender, prompter.width, prompter.height) then
        draw_visible_text(prompter)
        if prompter.show_speed then draw_label(prompter) end
        obs.gs_texrender_end(prompter.texrender)
    end
    obs.gs_blend_state_pop()

    local texture = obs.gs_texrender_get_texture(prompter.texrender)
    if not texture then return end
    -- The texture's colours are already multiplied by their transparency
    obs.gs_blend_state_push()
    obs.gs_blend_function(obs.GS_BLEND_ONE, obs.GS_BLEND_INVSRCALPHA)
    local effect = obs.obs_get_base_effect(obs.OBS_EFFECT_DEFAULT)
    while obs.gs_effect_loop(effect, "Draw") do
        obs.obs_source_draw(texture, 0, 0, 0, 0, false)
    end
    obs.gs_blend_state_pop()
end

obs.obs_register_source(info)

-- === HOTKEYS ===

-- Change each prompter's settings, as if the user had edited them
local function change_settings(change)
    for prompter in pairs(prompters) do
        local settings = obs.obs_source_get_settings(prompter.source)
        change(settings)
        obs.obs_source_update(prompter.source, settings)
        obs.obs_data_release(settings)
    end
end

local function change_speed(step)
    change_settings(function(settings)
        obs.obs_data_set_double(settings, "speed", limit_speed(obs.obs_data_get_double(settings, "speed") + step))
    end)
end

local hotkeys = {
    { name = "teleprompter_toggle", label = "Teleprompter: Pause or Resume", press = function()
        change_settings(function(settings)
            obs.obs_data_set_bool(settings, "paused", not obs.obs_data_get_bool(settings, "paused"))
        end)
    end },
    { name = "teleprompter_faster", label = "Teleprompter: Faster", press = function() change_speed(SPEED_STEP) end },
    { name = "teleprompter_slower", label = "Teleprompter: Slower", press = function() change_speed(-SPEED_STEP) end },
    { name = "teleprompter_top", label = "Teleprompter: Return to Top", press = function()
        for prompter in pairs(prompters) do prompter.offset = 0 end
    end },
    { name = "teleprompter_back", label = "Teleprompter: Jump Back", press = function()
        for prompter in pairs(prompters) do move_by_lines(prompter, -JUMP_BACK_LINES) end
    end },
    { name = "teleprompter_show_speed", label = "Teleprompter: Show or Hide Speed", press = function()
        change_settings(function(settings)
            obs.obs_data_set_bool(settings, "show_speed", not obs.obs_data_get_bool(settings, "show_speed"))
        end)
    end },
}

-- === OBS SCRIPT FUNCTIONS ===

function script_description()
    return "Adds a Teleprompter source, which scrolls text from a file.\n\n"
        .. "Add it to a scene from the + button under Sources, then set its keys in Settings > Hotkeys."
end

function script_load(settings)
    for _, hotkey in ipairs(hotkeys) do
        hotkey.id = obs.obs_hotkey_register_frontend(hotkey.name, hotkey.label, function(pressed)
            if pressed then hotkey.press() end
        end)
        local keys = obs.obs_data_get_array(settings, hotkey.name)
        obs.obs_hotkey_load(hotkey.id, keys)
        obs.obs_data_array_release(keys)
    end
end

function script_save(settings)
    for _, hotkey in ipairs(hotkeys) do
        local keys = obs.obs_hotkey_save(hotkey.id)
        obs.obs_data_set_array(settings, hotkey.name, keys)
        obs.obs_data_array_release(keys)
    end
end
