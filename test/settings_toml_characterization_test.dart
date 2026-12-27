// Characterization of the `[settings]` table: what the launcher loads from a
// hand-written file and what it writes back. The expected values were recorded
// from the code as it was before `Settings` was split into groups; a user's
// configuration must keep loading and saving exactly so.

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:toml/toml.dart';

/// Every key set, none to its default. `quick_pins` and `game_folders` carry
/// duplicates and spaces that loading removes.
const _everyKey = '''
[settings]
background = "bg.png"
guide_binding = "KEY_F1"
fallback_bindings = ["KEY_F2", "KEY_F3"]
accent = "#123456"
corner_radius_fraction = 0.5
tile_aspect_ratio = 1.5
launch_timeout_ms = 9000
close_timeout_ms = 7000
launcher_workspace = 7
app_workspace = 8
launcher_app_id = "other_id"
user_name = "Bob"
avatar = "  me.png  "
show_clock = false
show_network = false
show_battery = false
show_desktop_button = false
clock_format = "12h"
show_date = true
show_controller_battery = false
overscan_safe_area_fraction = 0.1
ui_scale = 1.25
folder_sources = ["steam", "local"]
hidden_entries = ["local:h", "local:i"]
favorite_entries = ["local:f", "local:g"]
game_folders = [" /g ", "/g", "", "/h"]
home_order = "config"
home_row_limit = 20
home_filters = true
grid_columns = 7
exe_runner = " umu-run "
source_steam = false
source_flatpak = false
source_desktop = true
source_emulation = false
close_steam_after_game = false
quick_pins = ["fsr4", "mako_output", "fsr4"]
language = "fr"
animations = false
sound_effects = false
sound_volume = 0.3
sound_device = " hw:1 "
screen_off_minutes = 15
auto_sleep_minutes = 30
led_mode = "white"
rumble_intensity = "low"
low_battery_warning_percent = 20
low_controller_battery_warning_percent = 10
battery_eco_enabled = true
battery_eco_threshold_percent = 20
battery_eco_tdp_watts = 8
battery_eco_fps_limit = 40
battery_eco_brightness_percent = 60
panel_saving_level = 2
ac_battery_profile_enabled = false
ac_tdp_watts = 28
ac_refresh_rate = 60
battery_tdp_watts = 12
battery_refresh_rate = 144
target_gamepad = "ds5"
smart_dock_enabled = true
quick_menu_complete = true

[settings.enhancements]
fsr4 = "on"
mako = true
optiscaler = false
level = 2
''';

/// Unknown keys and values, values out of range, and the legacy
/// `fsr4_upgrade`. Only what loads: a wrong type that throws is in [_badValues].
const _invalid = '''
[settings]
unknown_key = 1
accent = "cyan"
avatar = "   "
clock_format = "36h"
ui_scale = 9
home_order = "random"
home_row_limit = 1
grid_columns = 99
exe_runner = 4
quick_pins = "mako_output"
language = "de"
sound_volume = 7
sound_device = "  "
screen_off_minutes = 12
auto_sleep_minutes = 1000
led_mode = "pink"
rumble_intensity = 3
low_battery_warning_percent = 99
low_controller_battery_warning_percent = -1
battery_eco_threshold_percent = 2
battery_eco_tdp_watts = 40.6
battery_eco_fps_limit = 43
battery_eco_brightness_percent = 7
panel_saving_level = 9
ac_tdp_watts = 1
ac_refresh_rate = 90
battery_tdp_watts = "low"
battery_refresh_rate = -60
target_gamepad = "n64"
enhancements = "on"
fsr4_upgrade = true
''';

Map<String, dynamic> _load(String text) =>
    LauncherConfig.fromMap(TomlDocument.parse(text).toMap()).toMap();

String _save(String text) =>
    TomlDocument.fromMap(_load(text)).toString().trimRight();

/// What loading `key = value` alone gives for that key: the value written back,
/// or `throws`.
String _outcome(String key, Object value) {
  try {
    final map = LauncherConfig.fromMap({
      'settings': {key: value},
    }).toMap();
    return '${(map['settings'] as Map)[key]}';
  } on TypeError {
    return 'throws';
  }
}

const _probes = <Object>[
  'zz',
  true,
  -5,
  13,
  999999,
  2.6,
  ['a', 'a', 1],
];

Map<String, String> _badValues() => {
  for (final key in (_load(_everyKey)['settings'] as Map).keys.cast<String>())
    key: _probes.map((probe) => _outcome(key, probe)).join(' | '),
};

const _everyKeyLoaded = <String, dynamic>{
  r'''settings''': {
    r'''background''': r'''bg.png''',
    r'''guide_binding''': r'''KEY_F1''',
    r'''fallback_bindings''': [r'''KEY_F2''', r'''KEY_F3'''],
    r'''accent''': r'''#123456''',
    r'''corner_radius_fraction''': 0.5,
    r'''tile_aspect_ratio''': 1.5,
    r'''launch_timeout_ms''': 9000,
    r'''close_timeout_ms''': 7000,
    r'''launcher_workspace''': 7,
    r'''app_workspace''': 8,
    r'''launcher_app_id''': r'''other_id''',
    r'''user_name''': r'''Bob''',
    r'''avatar''': r'''me.png''',
    r'''show_clock''': false,
    r'''show_network''': false,
    r'''show_battery''': false,
    r'''show_desktop_button''': false,
    r'''clock_format''': r'''12h''',
    r'''show_date''': true,
    r'''show_controller_battery''': false,
    r'''overscan_safe_area_fraction''': 0.1,
    r'''ui_scale''': 1.25,
    r'''folder_sources''': [r'''steam''', r'''local'''],
    r'''hidden_entries''': [r'''local:h''', r'''local:i'''],
    r'''favorite_entries''': [r'''local:f''', r'''local:g'''],
    r'''game_folders''': [r'''/g''', r'''/h'''],
    r'''home_order''': r'''config''',
    r'''home_row_limit''': 20,
    r'''home_filters''': true,
    r'''grid_columns''': 7,
    r'''exe_runner''': r'''umu-run''',
    r'''source_steam''': false,
    r'''source_flatpak''': false,
    r'''source_desktop''': true,
    r'''source_emulation''': false,
    r'''close_steam_after_game''': false,
    r'''quick_pins''': [r'''fsr4''', r'''mako_output'''],
    r'''language''': r'''fr''',
    r'''animations''': false,
    r'''sound_effects''': false,
    r'''sound_volume''': 0.3,
    r'''sound_device''': r'''hw:1''',
    r'''screen_off_minutes''': 15,
    r'''auto_sleep_minutes''': 30,
    r'''led_mode''': r'''white''',
    r'''rumble_intensity''': r'''low''',
    r'''low_battery_warning_percent''': 20,
    r'''low_controller_battery_warning_percent''': 10,
    r'''battery_eco_enabled''': true,
    r'''battery_eco_threshold_percent''': 20,
    r'''battery_eco_tdp_watts''': 8,
    r'''battery_eco_fps_limit''': 40,
    r'''battery_eco_brightness_percent''': 60,
    r'''panel_saving_level''': 2,
    r'''ac_battery_profile_enabled''': false,
    r'''ac_tdp_watts''': 28,
    r'''ac_refresh_rate''': 60,
    r'''battery_tdp_watts''': 12,
    r'''battery_refresh_rate''': 144,
    r'''target_gamepad''': r'''ds5''',
    r'''smart_dock_enabled''': true,
    r'''quick_menu_complete''': true,
  },
  r'''menu''': <String>[],
};

const _everyKeySaved = r"""
menu = []

[settings]
background = 'bg.png'
guide_binding = 'KEY_F1'
fallback_bindings = ['KEY_F2', 'KEY_F3']
accent = '#123456'
corner_radius_fraction = 0.5
tile_aspect_ratio = 1.5
launch_timeout_ms = 9000
close_timeout_ms = 7000
launcher_workspace = 7
app_workspace = 8
launcher_app_id = 'other_id'
user_name = 'Bob'
avatar = 'me.png'
show_clock = false
show_network = false
show_battery = false
show_desktop_button = false
clock_format = '12h'
show_date = true
show_controller_battery = false
overscan_safe_area_fraction = 0.1
ui_scale = 1.25
folder_sources = ['steam', 'local']
hidden_entries = ['local:h', 'local:i']
favorite_entries = ['local:f', 'local:g']
game_folders = ['/g', '/h']
home_order = 'config'
home_row_limit = 20
home_filters = true
grid_columns = 7
exe_runner = 'umu-run'
source_steam = false
source_flatpak = false
source_desktop = true
source_emulation = false
close_steam_after_game = false
quick_pins = ['fsr4', 'mako_output']
language = 'fr'
animations = false
sound_effects = false
sound_volume = 0.3
sound_device = 'hw:1'
screen_off_minutes = 15
auto_sleep_minutes = 30
led_mode = 'white'
rumble_intensity = 'low'
low_battery_warning_percent = 20
low_controller_battery_warning_percent = 10
battery_eco_enabled = true
battery_eco_threshold_percent = 20
battery_eco_tdp_watts = 8
battery_eco_fps_limit = 40
battery_eco_brightness_percent = 60
panel_saving_level = 2
ac_battery_profile_enabled = false
ac_tdp_watts = 28
ac_refresh_rate = 60
battery_tdp_watts = 12
battery_refresh_rate = 144
target_gamepad = 'ds5'
smart_dock_enabled = true
quick_menu_complete = true""";

const _invalidLoaded = <String, dynamic>{
  r'''settings''': {
    r'''guide_binding''': r'''GAMEPAD_BTN_MODE''',
    r'''fallback_bindings''': <String>[],
    r'''accent''': r'''#38BDF8''',
    r'''corner_radius_fraction''': 0.012,
    r'''tile_aspect_ratio''': 1.0,
    r'''launch_timeout_ms''': 8000,
    r'''close_timeout_ms''': 5000,
    r'''launcher_workspace''': 1,
    r'''app_workspace''': 2,
    r'''launcher_app_id''': r'''fl_launcher''',
    r'''user_name''': r'''Kiosk''',
    r'''show_clock''': true,
    r'''show_network''': true,
    r'''show_battery''': true,
    r'''show_desktop_button''': true,
    r'''clock_format''': r'''24h''',
    r'''show_date''': false,
    r'''show_controller_battery''': true,
    r'''overscan_safe_area_fraction''': 0.05,
    r'''ui_scale''': 1.5,
    r'''folder_sources''': <String>[],
    r'''hidden_entries''': <String>[],
    r'''favorite_entries''': <String>[],
    r'''game_folders''': <String>[],
    r'''home_order''': r'''recent''',
    r'''home_row_limit''': 6,
    r'''home_filters''': false,
    r'''grid_columns''': 10,
    r'''exe_runner''': r'''''',
    r'''source_steam''': true,
    r'''source_flatpak''': true,
    r'''source_desktop''': false,
    r'''source_emulation''': true,
    r'''close_steam_after_game''': true,
    r'''quick_pins''': [r'''mako_output'''],
    r'''language''': r'''auto''',
    r'''animations''': true,
    r'''sound_effects''': true,
    r'''sound_volume''': 1.0,
    r'''sound_device''': r'''default''',
    r'''screen_off_minutes''': 10,
    r'''auto_sleep_minutes''': 30,
    r'''led_mode''': r'''off''',
    r'''rumble_intensity''': r'''high''',
    r'''low_battery_warning_percent''': 25,
    r'''low_controller_battery_warning_percent''': 25,
    r'''battery_eco_enabled''': true,
    r'''battery_eco_threshold_percent''': 5,
    r'''battery_eco_tdp_watts''': 15,
    r'''battery_eco_fps_limit''': 45,
    r'''battery_eco_brightness_percent''': 20,
    r'''panel_saving_level''': 4,
    r'''ac_battery_profile_enabled''': true,
    r'''ac_tdp_watts''': 5,
    r'''ac_refresh_rate''': 60,
    r'''battery_tdp_watts''': 10,
    r'''battery_refresh_rate''': 60,
    r'''target_gamepad''': r'''xb360''',
    r'''smart_dock_enabled''': false,
    r'''quick_menu_complete''': false,
  },
  r'''menu''': <String>[],
};

const _invalidSaved = r"""
menu = []

[settings]
guide_binding = 'GAMEPAD_BTN_MODE'
fallback_bindings = []
accent = '#38BDF8'
corner_radius_fraction = 0.012
tile_aspect_ratio = 1.0
launch_timeout_ms = 8000
close_timeout_ms = 5000
launcher_workspace = 1
app_workspace = 2
launcher_app_id = 'fl_launcher'
user_name = 'Kiosk'
show_clock = true
show_network = true
show_battery = true
show_desktop_button = true
clock_format = '24h'
show_date = false
show_controller_battery = true
overscan_safe_area_fraction = 0.05
ui_scale = 1.5
folder_sources = []
hidden_entries = []
favorite_entries = []
game_folders = []
home_order = 'recent'
home_row_limit = 6
home_filters = false
grid_columns = 10
exe_runner = ''
source_steam = true
source_flatpak = true
source_desktop = false
source_emulation = true
close_steam_after_game = true
quick_pins = ['mako_output']
language = 'auto'
animations = true
sound_effects = true
sound_volume = 1.0
sound_device = 'default'
screen_off_minutes = 10
auto_sleep_minutes = 30
led_mode = 'off'
rumble_intensity = 'high'
low_battery_warning_percent = 25
low_controller_battery_warning_percent = 25
battery_eco_enabled = true
battery_eco_threshold_percent = 5
battery_eco_tdp_watts = 15
battery_eco_fps_limit = 45
battery_eco_brightness_percent = 20
panel_saving_level = 4
ac_battery_profile_enabled = true
ac_tdp_watts = 5
ac_refresh_rate = 60
battery_tdp_watts = 10
battery_refresh_rate = 60
target_gamepad = 'xb360'
smart_dock_enabled = false
quick_menu_complete = false""";

const _emptyLoaded = <String, dynamic>{
  r'''settings''': {
    r'''guide_binding''': r'''GAMEPAD_BTN_MODE''',
    r'''fallback_bindings''': <String>[],
    r'''accent''': r'''#38BDF8''',
    r'''corner_radius_fraction''': 0.012,
    r'''tile_aspect_ratio''': 1.0,
    r'''launch_timeout_ms''': 8000,
    r'''close_timeout_ms''': 5000,
    r'''launcher_workspace''': 1,
    r'''app_workspace''': 2,
    r'''launcher_app_id''': r'''fl_launcher''',
    r'''user_name''': r'''Kiosk''',
    r'''show_clock''': true,
    r'''show_network''': true,
    r'''show_battery''': true,
    r'''show_desktop_button''': true,
    r'''clock_format''': r'''24h''',
    r'''show_date''': false,
    r'''show_controller_battery''': true,
    r'''overscan_safe_area_fraction''': 0.05,
    r'''ui_scale''': 1.0,
    r'''folder_sources''': <String>[],
    r'''hidden_entries''': <String>[],
    r'''favorite_entries''': <String>[],
    r'''game_folders''': <String>[],
    r'''home_order''': r'''recent''',
    r'''home_row_limit''': 12,
    r'''home_filters''': false,
    r'''grid_columns''': 4,
    r'''exe_runner''': r'''''',
    r'''source_steam''': true,
    r'''source_flatpak''': true,
    r'''source_desktop''': false,
    r'''source_emulation''': true,
    r'''close_steam_after_game''': true,
    r'''quick_pins''': [r'''mako_output'''],
    r'''language''': r'''auto''',
    r'''animations''': true,
    r'''sound_effects''': true,
    r'''sound_volume''': 0.7,
    r'''sound_device''': r'''default''',
    r'''screen_off_minutes''': 2,
    r'''auto_sleep_minutes''': 15,
    r'''led_mode''': r'''off''',
    r'''rumble_intensity''': r'''high''',
    r'''low_battery_warning_percent''': 15,
    r'''low_controller_battery_warning_percent''': 25,
    r'''battery_eco_enabled''': true,
    r'''battery_eco_threshold_percent''': 30,
    r'''battery_eco_tdp_watts''': 8,
    r'''battery_eco_fps_limit''': 30,
    r'''battery_eco_brightness_percent''': 50,
    r'''panel_saving_level''': 0,
    r'''ac_battery_profile_enabled''': true,
    r'''ac_tdp_watts''': 25,
    r'''ac_refresh_rate''': 144,
    r'''battery_tdp_watts''': 10,
    r'''battery_refresh_rate''': 60,
    r'''target_gamepad''': r'''xb360''',
    r'''smart_dock_enabled''': false,
    r'''quick_menu_complete''': false,
  },
  r'''menu''': <String>[],
};

const _emptySaved = r"""
menu = []

[settings]
guide_binding = 'GAMEPAD_BTN_MODE'
fallback_bindings = []
accent = '#38BDF8'
corner_radius_fraction = 0.012
tile_aspect_ratio = 1.0
launch_timeout_ms = 8000
close_timeout_ms = 5000
launcher_workspace = 1
app_workspace = 2
launcher_app_id = 'fl_launcher'
user_name = 'Kiosk'
show_clock = true
show_network = true
show_battery = true
show_desktop_button = true
clock_format = '24h'
show_date = false
show_controller_battery = true
overscan_safe_area_fraction = 0.05
ui_scale = 1.0
folder_sources = []
hidden_entries = []
favorite_entries = []
game_folders = []
home_order = 'recent'
home_row_limit = 12
home_filters = false
grid_columns = 4
exe_runner = ''
source_steam = true
source_flatpak = true
source_desktop = false
source_emulation = true
close_steam_after_game = true
quick_pins = ['mako_output']
language = 'auto'
animations = true
sound_effects = true
sound_volume = 0.7
sound_device = 'default'
screen_off_minutes = 2
auto_sleep_minutes = 15
led_mode = 'off'
rumble_intensity = 'high'
low_battery_warning_percent = 15
low_controller_battery_warning_percent = 25
battery_eco_enabled = true
battery_eco_threshold_percent = 30
battery_eco_tdp_watts = 8
battery_eco_fps_limit = 30
battery_eco_brightness_percent = 50
panel_saving_level = 0
ac_battery_profile_enabled = true
ac_tdp_watts = 25
ac_refresh_rate = 144
battery_tdp_watts = 10
battery_refresh_rate = 60
target_gamepad = 'xb360'
smart_dock_enabled = false
quick_menu_complete = false""";

const _badValueOutcomes = <String, String>{
  r'''background''':
      r'''zz | throws | throws | throws | throws | throws | throws''',
  r'''guide_binding''':
      r'''zz | throws | throws | throws | throws | throws | throws''',
  r'''fallback_bindings''':
      r'''throws | throws | throws | throws | throws | throws | [a, a, 1]''',
  r'''accent''':
      r'''#38BDF8 | throws | throws | throws | throws | throws | throws''',
  r'''corner_radius_fraction''':
      r'''throws | throws | -5.0 | 13.0 | 999999.0 | 2.6 | throws''',
  r'''tile_aspect_ratio''':
      r'''throws | throws | -5.0 | 13.0 | 999999.0 | 2.6 | throws''',
  r'''launch_timeout_ms''': r'''8000 | 8000 | -5 | 13 | 999999 | 8000 | 8000''',
  r'''close_timeout_ms''': r'''5000 | 5000 | -5 | 13 | 999999 | 5000 | 5000''',
  r'''launcher_workspace''':
      r'''throws | throws | -5 | 13 | 999999 | throws | throws''',
  r'''app_workspace''':
      r'''throws | throws | -5 | 13 | 999999 | throws | throws''',
  r'''launcher_app_id''':
      r'''zz | throws | throws | throws | throws | throws | throws''',
  r'''user_name''':
      r'''zz | throws | throws | throws | throws | throws | throws''',
  r'''avatar''': r'''zz | null | null | null | null | null | null''',
  r'''show_clock''':
      r'''throws | true | throws | throws | throws | throws | throws''',
  r'''show_network''':
      r'''throws | true | throws | throws | throws | throws | throws''',
  r'''show_battery''':
      r'''throws | true | throws | throws | throws | throws | throws''',
  r'''show_desktop_button''':
      r'''throws | true | throws | throws | throws | throws | throws''',
  r'''clock_format''': r'''24h | 24h | 24h | 24h | 24h | 24h | 24h''',
  r'''show_date''':
      r'''throws | true | throws | throws | throws | throws | throws''',
  r'''show_controller_battery''':
      r'''throws | true | throws | throws | throws | throws | throws''',
  r'''overscan_safe_area_fraction''':
      r'''throws | throws | -5.0 | 13.0 | 999999.0 | 2.6 | throws''',
  r'''ui_scale''': r'''throws | throws | 0.75 | 1.5 | 1.5 | 1.5 | throws''',
  r'''folder_sources''':
      r'''throws | throws | throws | throws | throws | throws | [a, 1]''',
  r'''hidden_entries''':
      r'''throws | throws | throws | throws | throws | throws | [a, 1]''',
  r'''favorite_entries''':
      r'''throws | throws | throws | throws | throws | throws | [a, a, 1]''',
  r'''game_folders''':
      r'''throws | throws | throws | throws | throws | throws | [a, 1]''',
  r'''home_order''':
      r'''recent | recent | recent | recent | recent | recent | recent''',
  r'''home_row_limit''': r'''12 | 12 | 6 | 13 | 100 | 12 | 12''',
  r'''home_filters''':
      r'''throws | true | throws | throws | throws | throws | throws''',
  r'''grid_columns''': r'''4 | 4 | 3 | 10 | 10 | 4 | 4''',
  r'''exe_runner''': r'''zz |  |  |  |  |  | ''',
  r'''source_steam''':
      r'''throws | true | throws | throws | throws | throws | throws''',
  r'''source_flatpak''':
      r'''throws | true | throws | throws | throws | throws | throws''',
  r'''source_desktop''':
      r'''throws | true | throws | throws | throws | throws | throws''',
  r'''source_emulation''':
      r'''throws | true | throws | throws | throws | throws | throws''',
  r'''close_steam_after_game''':
      r'''throws | true | throws | throws | throws | throws | throws''',
  r'''quick_pins''':
      r'''[mako_output] | [mako_output] | [mako_output] | [mako_output] | [mako_output] | [mako_output] | [a, 1]''',
  r'''language''': r'''auto | auto | auto | auto | auto | auto | auto''',
  r'''animations''':
      r'''throws | true | throws | throws | throws | throws | throws''',
  r'''sound_effects''':
      r'''throws | true | throws | throws | throws | throws | throws''',
  r'''sound_volume''': r'''throws | throws | 0.0 | 1.0 | 1.0 | 1.0 | throws''',
  r'''sound_device''':
      r'''zz | default | default | default | default | default | default''',
  r'''screen_off_minutes''': r'''2 | 2 | 2 | 15 | 30 | 2 | 2''',
  r'''auto_sleep_minutes''': r'''15 | 15 | 15 | 15 | 30 | 15 | 15''',
  r'''led_mode''': r'''off | off | off | off | off | off | off''',
  r'''rumble_intensity''':
      r'''high | high | high | high | high | high | high''',
  r'''low_battery_warning_percent''': r'''15 | 15 | 15 | 15 | 25 | 5 | 15''',
  r'''low_controller_battery_warning_percent''':
      r'''25 | 25 | 25 | 15 | 25 | 5 | 25''',
  r'''battery_eco_enabled''':
      r'''throws | true | throws | throws | throws | throws | throws''',
  r'''battery_eco_threshold_percent''': r'''30 | 30 | 5 | 15 | 30 | 5 | 30''',
  r'''battery_eco_tdp_watts''': r'''8 | 8 | 5 | 13 | 15 | 5 | 8''',
  r'''battery_eco_fps_limit''': r'''30 | 30 | 30 | 30 | 60 | 30 | 30''',
  r'''battery_eco_brightness_percent''':
      r'''50 | 50 | 20 | 20 | 100 | 20 | 50''',
  r'''panel_saving_level''': r'''0 | 0 | 0 | 4 | 4 | 3 | 0''',
  r'''ac_battery_profile_enabled''':
      r'''throws | true | throws | throws | throws | throws | throws''',
  r'''ac_tdp_watts''': r'''25 | 25 | 5 | 13 | 30 | 5 | 25''',
  r'''ac_refresh_rate''': r'''144 | 144 | 144 | 60 | 144 | 60 | 144''',
  r'''battery_tdp_watts''': r'''10 | 10 | 5 | 13 | 30 | 5 | 10''',
  r'''battery_refresh_rate''': r'''60 | 60 | 60 | 60 | 144 | 60 | 60''',
  r'''target_gamepad''':
      r'''xb360 | xb360 | xb360 | xb360 | xb360 | xb360 | xb360''',
  r'''smart_dock_enabled''':
      r'''throws | true | throws | throws | throws | throws | throws''',
  r'''quick_menu_complete''':
      r'''throws | true | throws | throws | throws | throws | throws''',
};

void main() {
  for (final (name, text, loaded, saved) in [
    ('every key', _everyKey, _everyKeyLoaded, _everyKeySaved),
    ('only invalid values', _invalid, _invalidLoaded, _invalidSaved),
    ('empty file', '', _emptyLoaded, _emptySaved),
  ]) {
    test('$name: loaded values', () {
      final actual = _load(text);
      expect(actual, loaded);
      expect(
        (actual['settings'] as Map).keys.toList(),
        (loaded['settings'] as Map).keys.toList(),
      );
    });

    test('$name: written text', () {
      expect(_save(text), saved);
    });

    test('$name: loading what was written changes nothing', () {
      expect(_save(saved), saved);
    });
  }

  test('each key with a value of the wrong kind or out of range', () {
    expect(_badValues(), _badValueOutcomes);
  });
}
