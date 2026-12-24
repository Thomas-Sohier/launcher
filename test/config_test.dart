import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:toml/toml.dart';

const _toml = '''
[settings]
user_name = "Thomas"
accent = "#FF8800"
app_workspace = 3
launch_timeout_ms = 12000
language = "fr"
sound_device = "hdmi:CARD=PCH,DEV=0"

[[menu]]
name = "Media"
[[menu.entry]]
id = "retroarch"
title = "RetroArch"
exec = "retroarch"
profile = "pausable"
guide_action = "pause_menu"
[[menu.entry]]
id = "streamer"
title = "Streamer"
exec = "streamer"
profile = "realtime"
guide_action = "open_menu"
''';

void main() {
  group('Config parsing', () {
    late LauncherConfig cfg;
    setUp(
      () => cfg = LauncherConfig.fromMap(TomlDocument.parse(_toml).toMap()),
    );

    test('settings parse with overrides and defaults', () {
      expect(cfg.settings.user.name, 'Thomas');
      expect(cfg.settings.accent.toARGB32(), 0xFFFF8800);
      expect(cfg.settings.session.appWorkspace, 3);
      expect(
        cfg.settings.session.launchTimeout,
        const Duration(milliseconds: 12000),
      );
      expect(cfg.settings.language, 'fr');
      expect(
        cfg.settings.session.closeTimeout,
        const Duration(seconds: 5),
      ); // default
      expect(cfg.settings.sound.device, 'hdmi:CARD=PCH,DEV=0');
      expect(
        Settings.fromMap(const {'sound_device': ' '}).sound.device,
        'default',
      );
      expect(cfg.settings.home.hiddenEntryIds, isEmpty);
      expect(
        Settings.fromMap(const {
          'hidden_entries': ['local:retroarch', 'other:host:3'],
        }).home.hiddenEntryIds,
        {'local:retroarch', 'other:host:3'},
      );
    });

    test('removed tiles survive a TOML round-trip', () {
      final hidden = cfg.settings.copyWith(
        home: cfg.settings.home.copyWith(hiddenEntryIds: {'local:retroarch'}),
      );
      final reloaded = LauncherConfig.fromMap(
        TomlDocument.parse(
          TomlDocument.fromMap(
            LauncherConfig(settings: hidden, sections: cfg.sections).toMap(),
          ).toString(),
        ).toMap(),
      );
      expect(reloaded.settings.home.hiddenEntryIds, {'local:retroarch'});
      expect(reloaded.allEntries.length, 2);
    });

    test('entries and profiles/actions parse', () {
      expect(cfg.allEntries.length, 2);
      final ml = cfg.entryById('streamer')!;
      expect(ml.profile, AppProfile.realtime);
      expect(ml.guideAction, GuideAction.openMenu);
      final ra = cfg.entryById('retroarch')!;
      expect(ra.profile, AppProfile.pausable);
      expect(ra.guideAction, GuideAction.pauseMenu);
      expect(ra.fullscreen, isTrue); // default
    });

    test('the removed window type of an older file is ignored', () {
      final old = LauncherConfig.fromMap(
        TomlDocument.parse(
          _toml.replaceFirst('[[menu.entry]]', '[[menu.entry]]\ntype = "x11"'),
        ).toMap(),
      );
      expect(old.allEntries, cfg.allEntries);
      expect(old.allEntries.first.toMap(), isNot(contains('type')));
    });

    test('historical close remains a close action', () {
      final entry = MenuEntry.fromMap(const {
        'id': 'legacy',
        'exec': 'streamer',
        'profile': 'realtime',
        'guide_action': 'close',
      });
      expect(entry.guideAction, GuideAction.close);
      expect(entry.toMap()['guide_action'], 'close');
    });

    test('duplicate ids are rejected', () {
      final dup = TomlDocument.parse('''
[[menu]]
name = "x"
[[menu.entry]]
id = "a"
exec = "a"
[[menu.entry]]
id = "a"
exec = "b"
''').toMap();
      expect(() => LauncherConfig.fromMap(dup), throwsFormatException);
    });

    test('missing exec is rejected', () {
      expect(
        () => MenuEntry.fromMap(const {'id': 'x', 'title': 'X'}),
        throwsFormatException,
      );
    });
  });

  group('parseColor', () {
    test('handles #RRGGBB and #AARRGGBB', () {
      expect(
        parseColor('#00E5FF', const Color(0x00000000)).toARGB32(),
        0xFF00E5FF,
      );
      expect(
        parseColor('#8000E5FF', const Color(0x00000000)).toARGB32(),
        0x8000E5FF,
      );
      expect(
        parseColor('nope', const Color(0xDEADBEEF)).toARGB32(),
        0xDEADBEEF,
      );
    });
  });
}
