import obspython as obs

# === CONFIGURATION ===
file_path = ""
source_name = ""
scroll_filter_name = "Scroll" 

# OBS's scroll filter jumps back to the top when its speed is exactly 0, so
# stop with a speed too slow to see (under a pixel a day) instead.
STOPPED_SPEED = 0.00001

# How long to hold the speed at 0 when returning to the top. OBS applies filter
# changes once per video frame, so this must be longer than a frame.
RETURN_TO_TOP_MS = 100

# === INTERNAL STATE ===
scroll_speed = 100                  # Default speed
is_scrolling = True                 # Current scrolling state

# === HOTKEY HANDLES ===
hotkey_toggle = None
hotkey_increase = None
hotkey_decrease = None
hotkey_return_to_top = None

# ------------------------------------------------------------

# === FUNCTIONS FOR MANAGING THE PROMPTER TEXT === 
def update_text():
    global file_path
    global source_name

    source = obs.obs_get_source_by_name(source_name)
    if source is not None:
        try:
            with open(file_path, 'r', encoding='utf-8-sig') as file:
                text = file.read()
            settings = obs.obs_data_create()
            obs.obs_data_set_string(settings, "text", text)
            obs.obs_source_update(source, settings)
            obs.obs_data_release(settings)

        except OSError as error:
            obs.script_log(obs.LOG_WARNING, f"Could not read {file_path}: {error.strerror}")
        except UnicodeDecodeError:
            obs.script_log(obs.LOG_WARNING, f"Could not read {file_path}: save the file as UTF-8 and try again")
        finally:
            obs.obs_source_release(source)

def load_scriptfile(props, prop):
    update_text()

def set_scroll_speed(speed):
    global source_name

    source = obs.obs_get_source_by_name(source_name)
    if source:
        filter = obs.obs_source_get_filter_by_name(source, scroll_filter_name)
        if filter:
            settings = obs.obs_source_get_settings(filter)
            obs.obs_data_set_double(settings, "speed_y", speed)
            obs.obs_source_update(filter, settings)
            obs.obs_data_release(settings)
            obs.obs_source_release(filter)
        obs.obs_source_release(source)

# Set the filter to the current speed, or stop it if scrolling is paused
def apply_speed():
    set_scroll_speed((scroll_speed if is_scrolling else 0) or STOPPED_SPEED)

def toggle_scroll(pressed):
    global is_scrolling
    if pressed:
        is_scrolling = not is_scrolling
        apply_speed()

def increase_speed(pressed):
    global scroll_speed
    if pressed:
        scroll_speed += 10
        apply_speed()

def decrease_speed(pressed):
    global scroll_speed
    if pressed:
        scroll_speed = max(0, scroll_speed - 10)
        apply_speed()

def return_to_top(pressed):
    if pressed:
        set_scroll_speed(0)
        obs.timer_remove(finish_return_to_top)
        obs.timer_add(finish_return_to_top, RETURN_TO_TOP_MS)

def finish_return_to_top():
    obs.timer_remove(finish_return_to_top)
    apply_speed()

# ------------------------------------------------------------
# === OBS SCRIPT FUNCTIONS ===

def script_description():
    return """
        Scrolling Text Controller
        Controls a scroll filter on a text source via hotkeys:
        - Toggle scroll on/off
        - Increase/decrease scroll speed
        - Return to the top of the text
        
        NOTE: source object must have a `scroll` filter called `Scroll`
        """
    
# === Properties UI ===
def script_properties():
    props = obs.obs_properties_create()

    obs.obs_properties_add_path(props, "script_path", "Script Path", obs.OBS_PATH_FILE, "Text (*.txt)", None)
    obs.obs_properties_add_int(props, "scroll_speed", "Scroll speed (pixels per second)", 1, 1000, 1)

    p = obs.obs_properties_add_list(props, "source", "Text Source", obs.OBS_COMBO_TYPE_EDITABLE, obs.OBS_COMBO_FORMAT_STRING)
    sources = obs.obs_enum_sources()
    if sources is not None:
        for source in sources:
            source_id = obs.obs_source_get_unversioned_id(source)
            if source_id in ["text_gdiplus", "text_ft2_source"]:
                name = obs.obs_source_get_name(source)
                obs.obs_property_list_add_string(p, name, name)

        obs.source_list_release(sources)

    obs.obs_properties_add_button(props, "button", "Load Script", load_scriptfile)
    return props

def script_defaults(settings):
    obs.obs_data_set_default_int(settings, "scroll_speed", 100)

# set up for hotkeys when loading the script
def script_load(settings):
    global hotkey_toggle, hotkey_increase, hotkey_decrease, hotkey_return_to_top

    hotkey_toggle = obs.obs_hotkey_register_frontend("toggle_scroll", "Toggle Scroll", toggle_scroll)
    hotkey_increase = obs.obs_hotkey_register_frontend("increase_scroll", "Increase Scroll Speed", increase_speed)
    hotkey_decrease = obs.obs_hotkey_register_frontend("decrease_scroll", "Decrease Scroll Speed", decrease_speed)
    hotkey_return_to_top = obs.obs_hotkey_register_frontend("return_to_top", "Return Scroll to Top", return_to_top)


    hotkeys = [("hotkey_toggle", hotkey_toggle),
               ("hotkey_increase", hotkey_increase),
               ("hotkey_decrease", hotkey_decrease),
               ("hotkey_return_to_top", hotkey_return_to_top)]

    for key, hotkey_id in hotkeys:
        hotkey_array = obs.obs_data_get_array(settings, key)
        obs.obs_hotkey_load(hotkey_id, hotkey_array)
        obs.obs_data_array_release(hotkey_array)

    apply_speed()

# save the hotkeys 
def script_save(settings):
    hotkeys = [("hotkey_toggle", hotkey_toggle),
            ("hotkey_increase", hotkey_increase),
            ("hotkey_decrease", hotkey_decrease),
            ("hotkey_return_to_top", hotkey_return_to_top)]

    for key, hotkey_id in hotkeys:
        hotkey_array = obs.obs_hotkey_save(hotkey_id)
        obs.obs_data_set_array(settings, key, hotkey_array)
        obs.obs_data_array_release(hotkey_array)

# Update the settings from the properties
def script_update(settings):
    global file_path
    global scroll_speed
    global source_name

    file_path = obs.obs_data_get_string(settings, "script_path")
    scroll_speed = obs.obs_data_get_int(settings, "scroll_speed")
    source_name = obs.obs_data_get_string(settings, "source")
    apply_speed()
