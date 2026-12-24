// OptiScaler on Linux/Proton. OptiScaler lives inside each game's binary
// folder (`OptiScaler.ini` next to the executable / `dxgi.dll`). The launcher
// updates only the `(section, key)` pairs it manages and keeps every other
// line, comment, ordering, and line ending of the user's `OptiScaler.ini`
// intact (such as `LoadReshade=true`).

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/enhancements/application/linux_programs.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/optiscaler.dart';
import 'package:switch_launcher/src/shared/io/atomic_file.dart';

/// A section-qualified INI key in `OptiScaler.ini`.
typedef OptiscalerIniKey = ({String section, String key});

class LinuxOptiscaler implements EnhancementPort {
  LinuxOptiscaler({
    Future<bool> Function(String path)? exists,
    Future<String> Function(String path)? read,
    Future<void> Function(String path, String content)? write,
  }) : _exists = exists ?? isFile,
       _read = read ?? ((path) => File(path).readAsString()),
       _write = write ?? atomicWriteString;

  final Future<bool> Function(String path) _exists;
  final Future<String> Function(String path) _read;
  final Future<void> Function(String path, String content) _write;

  @override
  Enhancement get system => optiscaler;

  /// OptiScaler is installed per game, not globally, so the backend itself is
  /// always available on Linux; [obstacle] checks the target game's folder.
  @override
  Future<EnhancementStatus> status() async => EnhancementStatus.detected;

  @override
  Future<EnhancementStatus> statusOf(EnhancementOption option) async =>
      EnhancementStatus.detected;

  /// Candidate `OptiScaler.ini` paths for [spec], most specific first.
  static List<String> candidateIniPaths(ApplicationLaunchSpec spec) {
    final dirs = <String>[];
    void addDir(String? dir) {
      if (dir == null || dir.isEmpty || dir == '.') return;
      if (!dirs.contains(dir)) dirs.add(dir);
    }

    addDir(spec.cwd);
    addDir(p.dirname(spec.executable));
    for (final arg in spec.arguments) {
      if (arg.toLowerCase().endsWith('.exe')) {
        addDir(p.dirname(arg));
      }
    }
    return [for (final dir in dirs) p.join(dir, 'OptiScaler.ini')];
  }

  Future<String?> _findIni(ApplicationLaunchSpec spec) async {
    for (final path in candidateIniPaths(spec)) {
      if (await _exists(path)) return path;
    }
    return null;
  }

  @override
  Future<String?> obstacle(
    ApplicationLaunchSpec spec,
    EnhancementValues values,
  ) async => await _findIni(spec) != null
      ? null
      : 'OptiScaler is not installed for this game';

  @override
  Future<ApplicationLaunchSpec> prepare(
    ApplicationLaunchSpec spec,
    EnhancementValues values,
  ) async {
    final iniPath = await _findIni(spec);
    if (iniPath == null) return spec;

    final updates = iniUpdates(values);
    if (updates.isEmpty) return spec;

    try {
      final original = await _read(iniPath);
      final updated = applyOptiscalerIni(original, updates);
      if (updated != original) {
        await _write(iniPath, updated);
      }
    } on FileSystemException {
      throw const EnhancementException(
        'OptiScaler.ini could not be updated for this game',
      );
    }
    return spec;
  }

  /// OptiScaler settings are read at game startup; no live reload.
  @override
  Future<void> update(EnhancementValues values) async {}

  /// Section-qualified INI keys to write for [values]. Options left on `auto`
  /// are skipped so existing `OptiScaler.ini` customizations are preserved
  /// untouched.
  static Map<OptiscalerIniKey, String> iniUpdates(EnhancementValues values) {
    final map = <OptiscalerIniKey, String>{};
    final upscaler = values[optiscalerUpscaler];
    if (upscaler != 'auto') {
      final dx12AndVulkan = upscaler == 'fsr31_12' ? 'fsr31' : upscaler;
      map[(section: 'Upscalers', key: 'Dx11Upscaler')] = upscaler;
      map[(section: 'Upscalers', key: 'Dx12Upscaler')] = dx12AndVulkan;
      map[(section: 'Upscalers', key: 'VulkanUpscaler')] = dx12AndVulkan;
    }

    final ratio = values[optiscalerQuality];
    if (ratio != 'auto') {
      map[(section: 'UpscaleRatio', key: 'UpscaleRatioOverrideEnabled')] =
          'true';
      map[(section: 'UpscaleRatio', key: 'UpscaleRatioOverrideValue')] = ratio;
    }

    final sharpness = values[optiscalerSharpness];
    if (sharpness == 'off') {
      map[(section: 'Sharpness', key: 'OverrideSharpness')] = 'false';
      map[(section: 'RCAS', key: 'Enabled')] = 'false';
    } else if (sharpness != 'auto') {
      map[(section: 'Sharpness', key: 'OverrideSharpness')] = 'true';
      map[(section: 'Sharpness', key: 'Sharpness')] = sharpness;
      map[(section: 'RCAS', key: 'Enabled')] = 'true';
    }

    final frameGen = values[optiscalerFrameGen];
    if (frameGen != 'auto') {
      map[(section: 'FrameGen', key: 'FGType')] = frameGen;
    }

    final outputScaling = values[optiscalerOutputScaling];
    if (outputScaling == 'off') {
      map[(section: 'OutputScaling', key: 'Enabled')] = 'false';
    } else if (outputScaling != 'auto') {
      map[(section: 'OutputScaling', key: 'Enabled')] = 'true';
      map[(section: 'OutputScaling', key: 'Multiplier')] = outputScaling;
    }

    final cas = values[optiscalerCas];
    if (cas == 'on') {
      map[(section: 'CAS', key: 'Enabled')] = 'true';
    } else if (cas == 'off') {
      map[(section: 'CAS', key: 'Enabled')] = 'false';
    }

    final mipmapBias = values[optiscalerMipmapBias];
    if (mipmapBias == 'off') {
      map[(section: 'Upscalers', key: 'MipmapBiasOverride')] = '0.0';
    } else if (mipmapBias != 'auto') {
      map[(section: 'Upscalers', key: 'MipmapBiasOverride')] = mipmapBias;
    }

    final overlay = values[optiscalerOverlay];
    if (overlay == 'on') {
      map[(section: 'Menu', key: 'OverlayMenu')] = 'true';
    } else if (overlay == 'off') {
      map[(section: 'Menu', key: 'OverlayMenu')] = 'false';
    }

    final showFps = values[optiscalerShowFps];
    if (showFps == 'on') {
      map[(section: 'Menu', key: 'ShowFps')] = 'true';
    } else if (showFps == 'off') {
      map[(section: 'Menu', key: 'ShowFps')] = 'false';
    }
    return map;
  }

  static final _sectionHeader = RegExp(r'^\s*\[([^\[\]]+)\]\s*$');
  static final _lineSplit = RegExp(r'\r\n|\n');

  static List<({String text, String eol})> _splitLines(String content) {
    if (content.isEmpty) return [];
    final lines = <({String text, String eol})>[];
    var start = 0;
    for (final match in _lineSplit.allMatches(content)) {
      lines.add((
        text: content.substring(start, match.start),
        eol: match.group(0)!,
      ));
      start = match.end;
    }
    if (start < content.length) {
      lines.add((text: content.substring(start), eol: ''));
    }
    return lines;
  }

  static bool _isCommentOrBlank(String line) {
    final trimmed = line.trimLeft();
    return trimmed.isEmpty ||
        trimmed.startsWith(';') ||
        trimmed.startsWith('#');
  }

  /// Parses `key=value` entries from [content], grouped by their `[Section]`.
  /// Comments and blank lines are skipped. Keys before any `[Section]` use
  /// an empty section name.
  static Map<OptiscalerIniKey, String> readOptiscalerIni(String content) {
    final result = <OptiscalerIniKey, String>{};
    var section = '';
    for (final line in _splitLines(content)) {
      final text = line.text;
      if (_isCommentOrBlank(text)) continue;
      final header = _sectionHeader.firstMatch(text);
      if (header != null) {
        section = header.group(1)!.trim();
        continue;
      }
      final eq = text.indexOf('=');
      if (eq <= 0) continue;
      final key = text.substring(0, eq).trim();
      final value = text.substring(eq + 1).trim();
      result[(section: section, key: key)] = value;
    }
    return result;
  }

  /// Updates section-qualified `key=value` pairs in [content], preserving
  /// comments, line order, unmanaged keys, and line endings (`\r\n` or `\n`).
  ///
  /// Missing keys in an existing section are appended at the end of that
  /// section. Missing sections are appended at the end of the file.
  static String applyOptiscalerIni(
    String content,
    Map<OptiscalerIniKey, String> updates,
  ) {
    if (updates.isEmpty) return content;

    final defaultEol = content.contains('\r\n') ? '\r\n' : '\n';
    final lines = _splitLines(content);

    // Normalized lookup of pending updates, preserving insertion order.
    final pending = <String, ({OptiscalerIniKey entry, String value})>{};
    for (final MapEntry(:key, :value) in updates.entries) {
      final id = '${key.section.toLowerCase()}\u0000${key.key.toLowerCase()}';
      pending[id] = (entry: key, value: value);
    }

    // Track the insertion index (after the last non-blank line) of each
    // existing section, keyed by lowercased section name.
    final sectionRanges = <String, int>{};
    var currentSection = '';
    var currentSectionLower = '';

    for (var i = 0; i < lines.length; i++) {
      final text = lines[i].text;
      final header = _sectionHeader.firstMatch(text);
      if (header != null) {
        currentSection = header.group(1)!.trim();
        currentSectionLower = currentSection.toLowerCase();
        sectionRanges.putIfAbsent(currentSectionLower, () => i + 1);
        continue;
      }

      if (currentSectionLower.isNotEmpty && text.trim().isNotEmpty) {
        sectionRanges[currentSectionLower] = i + 1;
      }

      if (_isCommentOrBlank(text)) continue;
      final eq = text.indexOf('=');
      if (eq <= 0) continue;
      final rawKey = text.substring(0, eq);
      final keyLower = rawKey.trim().toLowerCase();
      final id = '$currentSectionLower\u0000$keyLower';
      final match = pending.remove(id);
      if (match != null) {
        lines[i] = (text: '$rawKey=${match.value}', eol: lines[i].eol);
      }
    }

    if (pending.isEmpty) {
      return lines.map((l) => '${l.text}${l.eol}').join();
    }

    // Partition remaining updates into existing sections vs. new sections.
    final insertsByIndex = <int, List<({String text, String eol})>>{};
    final newSections =
        <String, List<({OptiscalerIniKey entry, String value})>>{};
    for (final item in pending.values) {
      final secLower = item.entry.section.toLowerCase();
      final insertAt = sectionRanges[secLower];
      if (insertAt != null) {
        insertsByIndex.putIfAbsent(insertAt, () => []).add((
          text: '${item.entry.key}=${item.value}',
          eol: defaultEol,
        ));
      } else {
        newSections.putIfAbsent(secLower, () => []).add(item);
      }
    }

    // Build output, inserting missing keys at the end of existing sections.
    final out = <({String text, String eol})>[];
    for (var i = 0; i <= lines.length; i++) {
      final inserted = insertsByIndex[i];
      if (inserted != null) {
        if (out.isNotEmpty && out.last.eol.isEmpty) {
          out[out.length - 1] = (text: out.last.text, eol: defaultEol);
        }
        out.addAll(inserted);
      }
      if (i < lines.length) {
        out.add(lines[i]);
      }
    }

    // Append brand-new sections at the end of the file.
    for (final items in newSections.values) {
      if (out.isNotEmpty) {
        if (out.last.eol.isEmpty) {
          out[out.length - 1] = (text: out.last.text, eol: defaultEol);
        }
        if (out.last.text.trim().isNotEmpty) {
          out.add((text: '', eol: defaultEol));
        }
      }
      out.add((text: '[${items.first.entry.section}]', eol: defaultEol));
      for (final item in items) {
        out.add((text: '${item.entry.key}=${item.value}', eol: defaultEol));
      }
    }

    return out.map((l) => '${l.text}${l.eol}').join();
  }
}
