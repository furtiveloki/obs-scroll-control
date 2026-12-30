"""A minimal stand-in for OBS's obspython module, so the script runs without OBS.

It counts references to sources, filters and data objects, so tests can check
that everything the script acquires is released. It also copies two behaviours
from the OBS source code:

- obs-source.c: updates to a video source or filter wait for the next frame, so
  only the last of several quick updates takes effect. Call tick() for a frame.
- scroll-filter.c: a vertical speed of exactly 0 resets the scroll position.
"""

LOG_WARNING = 200
OBS_PATH_FILE = 0
OBS_COMBO_TYPE_EDITABLE = 1
OBS_COMBO_FORMAT_STRING = 3


class Data:
    def __init__(self, values=None):
        self.values = dict(values or {})
        self.defaults = {}
        self.refs = 0


class Source:
    def __init__(self, name, filters=()):
        self.name = name
        self.settings = Data()
        self.filters = {f.name: f for f in filters}
        self.refs = 0

    def updated(self):
        pass


class ScrollFilter(Source):
    def __init__(self, name="Scroll"):
        super().__init__(name)
        self.offset_y = 0.0

    @property
    def speed_y(self):
        return self.settings.values.get("speed_y", 0)

    def updated(self):
        if self.speed_y == 0:
            self.offset_y = 0.0


class FakeObs:
    LOG_WARNING = LOG_WARNING
    OBS_PATH_FILE = OBS_PATH_FILE
    OBS_COMBO_TYPE_EDITABLE = OBS_COMBO_TYPE_EDITABLE
    OBS_COMBO_FORMAT_STRING = OBS_COMBO_FORMAT_STRING

    def __init__(self):
        self.sources = {}
        self.logs = []
        self.acquired = []
        self.pending = []
        self.timers = []
        self.hotkeys = {}

    def run_timers(self):
        """Fire every timer once. Like OBS's, they repeat until removed."""
        for callback in list(self.timers):
            callback()

    def tick(self):
        """Render one video frame."""
        pending, self.pending = self.pending, []
        for source in pending:
            source.updated()

    def add_source(self, source):
        self.sources[source.name] = source
        return source

    def leaked(self):
        return [item for item in self.acquired if item.refs != 0]

    def _acquire(self, item):
        if item is not None:
            item.refs += 1
            self.acquired.append(item)
        return item

    @staticmethod
    def _release(item):
        item.refs -= 1

    # Sources
    def obs_get_source_by_name(self, name):
        return self._acquire(self.sources.get(name))

    def obs_source_get_filter_by_name(self, source, name):
        return self._acquire(source.filters.get(name))

    def obs_source_get_settings(self, source):
        return self._acquire(source.settings)

    def obs_source_update(self, source, settings):
        source.settings.values.update(settings.values)
        self.pending.append(source)

    def obs_source_release(self, source):
        self._release(source)

    # Data
    def obs_data_create(self):
        return self._acquire(Data())

    def obs_data_release(self, data):
        self._release(data)

    def obs_data_set_string(self, data, key, value):
        data.values[key] = value

    def obs_data_set_int(self, data, key, value):
        data.values[key] = int(value)

    def obs_data_set_double(self, data, key, value):
        data.values[key] = float(value)

    def obs_data_set_default_int(self, data, key, value):
        data.defaults[key] = int(value)

    def obs_data_get_string(self, data, key):
        return data.values.get(key, data.defaults.get(key, ""))

    def obs_data_get_int(self, data, key):
        return int(data.values.get(key, data.defaults.get(key, 0)))

    # Properties
    def obs_properties_create(self):
        return {}

    def obs_properties_add_path(self, props, name, label, *_):
        props[name] = label

    def obs_properties_add_int(self, props, name, label, *_):
        props[name] = label

    def obs_properties_add_list(self, props, name, label, *_):
        props[name] = label
        return []

    def obs_properties_add_button(self, props, name, label, _callback):
        props[name] = label

    def obs_enum_sources(self):
        return None

    # Timers
    def timer_add(self, callback, _milliseconds):
        self.timers.append(callback)

    def timer_remove(self, callback):
        if callback in self.timers:
            self.timers.remove(callback)

    # Hotkeys: the id is the registered name, and the bindings are a Data object
    def obs_hotkey_register_frontend(self, name, _description, callback):
        self.hotkeys[name] = {"callback": callback, "bindings": None}
        return name

    def obs_hotkey_load(self, hotkey_id, bindings):
        self.hotkeys[hotkey_id]["bindings"] = bindings.values.get("keys")

    def obs_hotkey_save(self, hotkey_id):
        return self._acquire(Data({"keys": self.hotkeys[hotkey_id]["bindings"]}))

    def obs_data_get_array(self, data, key):
        return self._acquire(Data({"keys": data.values.get(key)}))

    def obs_data_set_array(self, data, key, array):
        data.values[key] = array.values["keys"]

    def obs_data_array_release(self, array):
        self._release(array)

    # Logging
    def script_log(self, level, message):
        self.logs.append((level, message))
