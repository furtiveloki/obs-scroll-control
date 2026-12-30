-- Adds a Teleprompter source to OBS: text from a file that scrolls, controlled
-- by hotkeys. PROTOTYPE.
--
-- The speed and paused state are kept in the source's own settings, so other
-- programs can read and change them through OBS's websocket server.

local obs = obslua

local MAX_SPEED = 1000
local SPEED_STEP = 10

-- The speed overlay, in pixels
local LABEL_FONT_SIZE = 32
local LABEL_PADDING = 10
local LABEL_BOX_SIZE = 100 -- the box is drawn at this size, then stretched to fit

local prompters = {} -- every Teleprompter source that currently exists

-- === SCROLLING ===

local function limit(value, highest)
    return math.max(0, math.min(highest, value))
end

local function limit_speed(speed)
    return limit(speed, MAX_SPEED)
end

-- The new scroll position, in pixels from the top of the text
local function advance(offset, distance, text_height, loop)
    if text_height <= 0 then return 0 end
    offset = offset + distance
    if loop then return offset % text_height end
    return math.min(offset, text_height)
end

-- === THE TELEPROMPTER SOURCE ===

-- OBS's FreeType text source works on Windows, macOS and Linux. It also
-- reloads the file by itself when the file changes.
local function text_settings(settings)
    local text = obs.obs_data_create()
    local font = obs.obs_data_get_obj(settings, "font")
    local color = obs.obs_data_get_int(settings, "color")
    obs.obs_data_set_obj(text, "font", font)
    obs.obs_data_set_int(text, "color1", color)
    obs.obs_data_set_int(text, "color2", color)
    obs.obs_data_set_int(text, "custom_width", obs.obs_data_get_int(settings, "width"))
    obs.obs_data_set_bool(text, "word_wrap", true)
    obs.obs_data_set_bool(text, "from_file", true)
    obs.obs_data_set_string(text, "text_file", obs.obs_data_get_string(settings, "file"))

    -- Identifies these settings, so the text is only reloaded when they change
    local key = table.concat({
        obs.obs_data_get_string(settings, "file"), color,
        obs.obs_data_get_int(settings, "width"), obs.obs_data_get_json(font),
    }, "\n")
    obs.obs_data_release(font)
    return text, key
end

-- The small overlay that shows the speed, in the same typeface and colour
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

local function create_label_box()
    local settings = obs.obs_data_create()
    obs.obs_data_set_int(settings, "color", 0xC0000000) -- mostly opaque black
    obs.obs_data_set_int(settings, "width", LABEL_BOX_SIZE)
    obs.obs_data_set_int(settings, "height", LABEL_BOX_SIZE)
    local box = obs.obs_source_create_private("color_source_v3", "Teleprompter speed box", settings)
    obs.obs_data_release(settings)
    return box
end

-- The background's red, green, blue and alpha, from 0 to 1. The colours are
-- multiplied by the alpha, to match how the rest of the texture is blended.
local function read_background(settings)
    if not obs.obs_data_get_bool(settings, "background") then return { 0, 0, 0, 0 } end
    local color = obs.obs_data_get_int(settings, "background_color")
    local alpha = limit(obs.obs_data_get_int(settings, "background_opacity"), 100) / 100
    local function channel(position) -- OBS keeps red in the lowest byte
        return math.floor(color / 256 ^ position) % 256 / 255 * alpha
    end
    return { channel(0), channel(1), channel(2), alpha }
end

local function read_settings(prompter, settings)
    prompter.speed = limit_speed(obs.obs_data_get_double(settings, "speed"))
    prompter.paused = obs.obs_data_get_bool(settings, "paused")
    prompter.loop = obs.obs_data_get_bool(settings, "loop")
    prompter.width = obs.obs_data_get_int(settings, "width")
    prompter.height = obs.obs_data_get_int(settings, "height")
    prompter.file = obs.obs_data_get_string(settings, "file")
    prompter.show_speed = obs.obs_data_get_bool(settings, "show_speed")
    prompter.background = read_background(settings)
end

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
    obs.obs_data_set_default_int(settings, "background_color", 0xFF000000)
    obs.obs_data_set_default_int(settings, "background_opacity", 100)
    obs.obs_data_set_default_int(settings, "width", 1500)
    obs.obs_data_set_default_int(settings, "height", 600)
    obs.obs_data_set_default_double(settings, "speed", 100)
    obs.obs_data_set_default_bool(settings, "loop", true)
    obs.obs_data_set_default_bool(settings, "show_speed", true)
end

info.get_properties = function()
    local props = obs.obs_properties_create()
    obs.obs_properties_add_path(props, "file", "Text file (UTF-8)", obs.OBS_PATH_FILE, "Text (*.txt)", nil)
    obs.obs_properties_add_font(props, "font", "Font")
    obs.obs_properties_add_color(props, "color", "Text colour")

    -- A group with its own checkbox: unticked means transparent
    local background = obs.obs_properties_create()
    obs.obs_properties_add_color(background, "background_color", "Colour")
    obs.obs_properties_add_int_slider(background, "background_opacity", "Opacity (%)", 0, 100, 1)
    obs.obs_properties_add_group(props, "background", "Background", obs.OBS_GROUP_CHECKABLE, background)

    obs.obs_properties_add_int(props, "width", "Width", 100, 4096, 1)
    obs.obs_properties_add_int(props, "height", "Height", 100, 4096, 1)
    obs.obs_properties_add_float_slider(props, "speed", "Speed (pixels per second)", 0, MAX_SPEED, 1)
    obs.obs_properties_add_bool(props, "loop", "Start again at the end")
    obs.obs_properties_add_bool(props, "paused", "Paused")
    obs.obs_properties_add_bool(props, "show_speed", "Show the speed in the corner")
    return props
end

info.create = function(settings, source)
    local prompter = { source = source, offset = 0 }
    read_settings(prompter, settings)
    local text, key = text_settings(settings)
    prompter.text = obs.obs_source_create_private("text_ft2_source_v2", "Teleprompter text", text)
    prompter.text_key = key
    obs.obs_data_release(text)

    local label, label_key = label_settings(settings, prompter.speed)
    prompter.label = obs.obs_source_create_private("text_ft2_source_v2", "Teleprompter speed", label)
    prompter.label_key = label_key
    obs.obs_data_release(label)
    prompter.label_box = create_label_box()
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
    if prompter.file ~= old_file then prompter.offset = 0 end

    local text, key = text_settings(settings)
    if key ~= prompter.text_key then
        obs.obs_source_update(prompter.text, text)
        prompter.text_key = key
    end
    obs.obs_data_release(text)

    local label, label_key = label_settings(settings, prompter.speed)
    if label_key ~= prompter.label_key then
        obs.obs_source_update(prompter.label, label)
        prompter.label_key = label_key
    end
    obs.obs_data_release(label)
end

info.get_width = function(prompter) return prompter.width end
info.get_height = function(prompter) return prompter.height end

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

-- Draw the speed on a dark box in the top right corner
local function draw_label(prompter)
    local width = obs.obs_source_get_width(prompter.label)
    local height = obs.obs_source_get_height(prompter.label)
    local box_width, box_height = width + 2 * LABEL_PADDING, height + 2 * LABEL_PADDING
    local x = prompter.width - box_width
    draw_source(prompter.label_box, x, 0, box_width / LABEL_BOX_SIZE, box_height / LABEL_BOX_SIZE)
    draw_source(prompter.label, x + LABEL_PADDING, LABEL_PADDING)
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
    draw_source(prompter.text, 0, y)
    while prompter.loop and text_height > 0 and y + text_height < prompter.height do
        y = y + text_height
        draw_source(prompter.text, 0, y)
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
