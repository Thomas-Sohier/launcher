// Linux backend for APU 3-tier power limits (SPL / sPPT / fPPT) and thermal
// ceiling.
//
// Prefers the kernel `firmware-attributes` sysfs interface (e.g.
// `lenovo-wmi-other` on Linux 6.13+ / Bazzite) when writable, falling back to
// `ryzenadj` via fixed argv (never a shell) when sysfs is unavailable.
//
// All filesystem operations go through [SysfsFs] (zero `*Sync` calls).

import 'dart:io';
import 'dart:math' as math;

import 'package:launcher_hardware/src/apu_power_port.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:path/path.dart' as p;

/// Probes whether `ryzenadj` can be invoked with sufficient privileges.
typedef RyzenadjUsabilityProbe = Future<bool> Function();

enum _PowerWriteOrder {
  /// Write fPPT -> sPPT -> SPL when raising limits so `sPPT <= fPPT` and
  /// `SPL <= sPPT` are never transiently violated.
  fpptFirst,

  /// Write SPL -> sPPT -> fPPT when lowering limits so `SPL <= sPPT` and
  /// `sPPT <= fPPT` are never transiently violated.
  splFirst,
}

class _TierBounds {
  const _TierBounds({this.minWatts, this.maxWatts});

  final int? minWatts;
  final int? maxWatts;
}

class _SysfsProbeResult {
  const _SysfsProbeResult({
    required this.splWritable,
    required this.spptWritable,
    required this.fpptWritable,
    required this.thermalAttr,
    required this.capabilities,
  });

  final bool splWritable;
  final bool spptWritable;
  final bool fpptWritable;
  final String? thermalAttr;
  final ApuPowerCapabilities capabilities;

  bool get isUsable => capabilities.isSupported;
}

class LinuxApuPower implements ApuPowerPort {
  LinuxApuPower({
    this.firmwareAttributesPath = defaultFirmwareAttributesPath,
    SysfsFs fs = const LinuxSysfsFs(),
    CommandRunner? runCommand,
    ProgramProbe? probe,
    RyzenadjUsabilityProbe? ryzenadjUsable,
  }) : _fs = fs,
       _runCommand = runCommand ?? Process.run,
       _probe = probe ?? ProgramProbe(),
       _ryzenadjUsable = ryzenadjUsable;

  static const defaultFirmwareAttributesPath =
      '/sys/class/firmware-attributes/lenovo-wmi-other/attributes';

  static const _splAttr = 'ppt_pl1_spl';
  static const _spptAttr = 'ppt_pl2_sppt';
  static const _fpptAttr = 'ppt_pl3_fppt';
  static const _thermalAttrCandidates = <String>['tctl_temp', 'cpu_temp_limit'];

  final String firmwareAttributesPath;
  final SysfsFs _fs;
  final CommandRunner _runCommand;
  final ProgramProbe _probe;
  final RyzenadjUsabilityProbe? _ryzenadjUsable;
  bool? _cachedRyzenadjUsable;

  String _currentPath(String attr) =>
      p.join(firmwareAttributesPath, attr, 'current_value');

  String _minPath(String attr) =>
      p.join(firmwareAttributesPath, attr, 'min_value');

  String _maxPath(String attr) =>
      p.join(firmwareAttributesPath, attr, 'max_value');

  Future<bool> _isAttrWritable(String attr) async {
    final path = _currentPath(attr);
    return await _fs.exists(path) && await _fs.isWritable(path);
  }

  Future<int?> _readInt(String path) async {
    final raw = await _fs.read(path);
    if (raw == null) return null;
    return int.tryParse(raw.trim());
  }

  Future<String?> _findThermalAttr({required bool requireWritable}) async {
    for (final candidate in _thermalAttrCandidates) {
      final path = _currentPath(candidate);
      if (!await _fs.exists(path)) continue;
      if (!requireWritable || await _fs.isWritable(path)) {
        return candidate;
      }
    }
    return null;
  }

  Future<_TierBounds> _readTierBounds(String attr) async {
    final rawMin = await _readInt(_minPath(attr));
    final rawMax = await _readInt(_maxPath(attr));
    final minVal = (rawMin != null && rawMin > 0) ? rawMin : null;
    var maxVal = (rawMax != null && rawMax > 0) ? rawMax : null;
    if (minVal != null && maxVal != null && maxVal < minVal) {
      maxVal = minVal;
    }
    return _TierBounds(minWatts: minVal, maxWatts: maxVal);
  }

  Future<bool> _canUseRyzenadj() async {
    final cached = _cachedRyzenadjUsable;
    if (cached != null) return cached;

    if (!await _probe.has('ryzenadj')) {
      _cachedRyzenadjUsable = false;
      return false;
    }

    bool usable;
    if (_ryzenadjUsable != null) {
      usable = await _ryzenadjUsable();
    } else {
      try {
        final result = await _runCommand('ryzenadj', const ['--info']);
        usable = result.exitCode == 0;
      } on Object {
        usable = false;
      }
    }
    _cachedRyzenadjUsable = usable;
    return usable;
  }

  Future<_SysfsProbeResult> _probeSysfs() async {
    final splWritable = await _isAttrWritable(_splAttr);
    final spptWritable = await _isAttrWritable(_spptAttr);
    final fpptWritable = await _isAttrWritable(_fpptAttr);
    final thermalAttr = await _findThermalAttr(requireWritable: true);

    if (!spptWritable && !fpptWritable && thermalAttr == null) {
      return _SysfsProbeResult(
        splWritable: splWritable,
        spptWritable: false,
        fpptWritable: false,
        thermalAttr: null,
        capabilities: ApuPowerCapabilities.unsupported,
      );
    }

    final splBounds = await _readTierBounds(_splAttr);
    final spptBounds = await _readTierBounds(_spptAttr);
    final fpptBounds = await _readTierBounds(_fpptAttr);

    int? minWatts;
    int? maxWatts;
    for (final bounds in [splBounds, spptBounds, fpptBounds]) {
      if (bounds.minWatts != null) {
        minWatts = minWatts == null
            ? bounds.minWatts!
            : math.min(minWatts, bounds.minWatts!);
      }
      if (bounds.maxWatts != null) {
        maxWatts = maxWatts == null
            ? bounds.maxWatts!
            : math.max(maxWatts, bounds.maxWatts!);
      }
    }

    final resolvedMinWatts = minWatts ?? 5;
    final resolvedMaxWatts = math.max(resolvedMinWatts, maxWatts ?? 43);

    int? minTemp;
    int? maxTemp;
    if (thermalAttr != null) {
      minTemp = await _readInt(_minPath(thermalAttr));
      maxTemp = await _readInt(_maxPath(thermalAttr));
    }
    final resolvedMinTemp = (minTemp != null && minTemp > 0) ? minTemp : 65;
    final resolvedMaxTemp = math.max(
      resolvedMinTemp,
      (maxTemp != null && maxTemp > 0) ? maxTemp : 95,
    );

    return _SysfsProbeResult(
      splWritable: splWritable,
      spptWritable: spptWritable,
      fpptWritable: fpptWritable,
      thermalAttr: thermalAttr,
      capabilities: ApuPowerCapabilities(
        supportsSppt: spptWritable,
        supportsFppt: fpptWritable,
        supportsThermalLimit: thermalAttr != null,
        minWatts: resolvedMinWatts,
        maxWatts: resolvedMaxWatts,
        minSplWatts: splBounds.minWatts,
        maxSplWatts: splBounds.maxWatts,
        minSpptWatts: spptBounds.minWatts,
        maxSpptWatts: spptBounds.maxWatts,
        minFpptWatts: fpptBounds.minWatts,
        maxFpptWatts: fpptBounds.maxWatts,
        minTempC: resolvedMinTemp,
        maxTempC: resolvedMaxTemp,
      ),
    );
  }

  @override
  Future<ApuPowerCapabilities> capabilities() async {
    final sysfs = await _probeSysfs();
    if (sysfs.isUsable) return sysfs.capabilities;

    if (await _canUseRyzenadj()) {
      return const ApuPowerCapabilities(
        supportsSppt: true,
        supportsFppt: true,
        supportsThermalLimit: true,
      );
    }

    return ApuPowerCapabilities.unsupported;
  }

  @override
  Future<ApuPowerLimits?> read() async {
    try {
      final spl = await _readInt(_currentPath(_splAttr));
      final sppt = await _readInt(_currentPath(_spptAttr));
      final fppt = await _readInt(_currentPath(_fpptAttr));
      final thermalAttr = await _findThermalAttr(requireWritable: false);
      final temp = thermalAttr == null
          ? null
          : await _readInt(_currentPath(thermalAttr));

      if (spl == null && sppt == null && fppt == null && temp == null) {
        return null;
      }

      return ApuPowerLimits(
        splWatts: spl,
        spptWatts: sppt,
        fpptWatts: fppt,
        thermalLimitC: temp,
      );
    } on FileSystemException catch (e) {
      throw ApuPowerException('Could not read APU power limits: ${e.message}');
    } on Object catch (e) {
      throw ApuPowerException('Could not read APU power limits: $e');
    }
  }

  @override
  Future<void> apply({
    int? splWatts,
    int? spptWatts,
    int? fpptWatts,
    int? thermalLimitC,
  }) async {
    if (splWatts == null &&
        spptWatts == null &&
        fpptWatts == null &&
        thermalLimitC == null) {
      return;
    }

    final sysfs = await _probeSysfs();
    if (sysfs.isUsable) {
      final caps = sysfs.capabilities;
      final normalized = _normalizeLimits(
        caps: caps,
        splWatts: splWatts,
        spptWatts: spptWatts,
        fpptWatts: fpptWatts,
        thermalLimitC: thermalLimitC,
      );
      await _applySysfs(sysfs, normalized);
      return;
    }

    if (await _canUseRyzenadj()) {
      const caps = ApuPowerCapabilities(
        supportsSppt: true,
        supportsFppt: true,
        supportsThermalLimit: true,
      );
      final normalized = _normalizeLimits(
        caps: caps,
        splWatts: splWatts,
        spptWatts: spptWatts,
        fpptWatts: fpptWatts,
        thermalLimitC: thermalLimitC,
      );
      await _applyRyzenadj(normalized);
      return;
    }

    throw const ApuPowerException('APU power control is not available');
  }

  ApuPowerLimits _normalizeLimits({
    required ApuPowerCapabilities caps,
    int? splWatts,
    int? spptWatts,
    int? fpptWatts,
    int? thermalLimitC,
  }) {
    int? spl = splWatts?.clamp(
      caps.effectiveMinSplWatts,
      caps.effectiveMaxSplWatts,
    );
    int? sppt = spptWatts?.clamp(
      caps.effectiveMinSpptWatts,
      caps.effectiveMaxSpptWatts,
    );
    if (spl != null && sppt != null && sppt < spl) {
      if (spl <= caps.effectiveMaxSpptWatts) {
        sppt = spl;
      } else {
        sppt = caps.effectiveMaxSpptWatts;
        spl = sppt;
      }
    }
    int? fppt = fpptWatts?.clamp(
      caps.effectiveMinFpptWatts,
      caps.effectiveMaxFpptWatts,
    );
    if (fppt != null) {
      final floor = sppt ?? spl ?? caps.effectiveMinFpptWatts;
      if (fppt < floor) {
        fppt = floor.clamp(
          caps.effectiveMinFpptWatts,
          caps.effectiveMaxFpptWatts,
        );
      }
    }
    final temp = thermalLimitC?.clamp(caps.minTempC, caps.maxTempC);

    return ApuPowerLimits(
      splWatts: spl,
      spptWatts: sppt,
      fpptWatts: fppt,
      thermalLimitC: temp,
    );
  }

  Future<void> _applySysfs(
    _SysfsProbeResult sysfs,
    ApuPowerLimits limits,
  ) async {
    final splPath = _currentPath(_splAttr);
    final spptPath = _currentPath(_spptAttr);
    final fpptPath = _currentPath(_fpptAttr);

    final originals = <String, String>{};
    Future<int?> readOriginalInt(String path) async {
      try {
        final raw = await _fs.read(path);
        if (raw != null && raw.trim().isNotEmpty) {
          final trimmed = raw.trim();
          originals[path] = trimmed;
          return int.tryParse(trimmed);
        }
      } on Object {
        // Unreadable before write: still attempt write.
      }
      return null;
    }

    final currentSpl = (limits.splWatts != null && sysfs.splWritable)
        ? await readOriginalInt(splPath)
        : null;
    final currentSppt = (limits.spptWatts != null && sysfs.spptWritable)
        ? await readOriginalInt(spptPath)
        : null;
    final currentFppt = (limits.fpptWatts != null && sysfs.fpptWritable)
        ? await readOriginalInt(fpptPath)
        : null;

    if (limits.thermalLimitC != null && sysfs.thermalAttr != null) {
      await readOriginalInt(_currentPath(sysfs.thermalAttr!));
    }

    final isRaising =
        (limits.fpptWatts != null &&
            currentFppt != null &&
            limits.fpptWatts! > currentFppt) ||
        (limits.spptWatts != null &&
            currentSppt != null &&
            limits.spptWatts! > currentSppt) ||
        (limits.splWatts != null &&
            currentSpl != null &&
            limits.splWatts! > currentSpl);
    final order = isRaising
        ? _PowerWriteOrder.fpptFirst
        : _PowerWriteOrder.splFirst;

    final powerWrites = switch (order) {
      _PowerWriteOrder.fpptFirst => <(String path, String value)>[
        if (limits.fpptWatts != null && sysfs.fpptWritable)
          (fpptPath, '${limits.fpptWatts}'),
        if (limits.spptWatts != null && sysfs.spptWritable)
          (spptPath, '${limits.spptWatts}'),
        if (limits.splWatts != null && sysfs.splWritable)
          (splPath, '${limits.splWatts}'),
      ],
      _PowerWriteOrder.splFirst => <(String path, String value)>[
        if (limits.splWatts != null && sysfs.splWritable)
          (splPath, '${limits.splWatts}'),
        if (limits.spptWatts != null && sysfs.spptWritable)
          (spptPath, '${limits.spptWatts}'),
        if (limits.fpptWatts != null && sysfs.fpptWritable)
          (fpptPath, '${limits.fpptWatts}'),
      ],
    };

    final writes = <(String path, String value)>[
      ...powerWrites,
      if (limits.thermalLimitC != null && sysfs.thermalAttr != null)
        (_currentPath(sysfs.thermalAttr!), '${limits.thermalLimitC}'),
    ];
    if (writes.isEmpty) return;

    final changed = <String>[];
    Object? failure;

    for (final (path, value) in writes) {
      if (originals[path] == value) continue;

      try {
        await _fs.write(path, value);
        changed.add(path);
      } on Object catch (e) {
        failure = e;
        break;
      }
    }

    if (failure != null) {
      await _rollback(changed, originals);
      if (failure is ApuPowerException) throw failure;
      if (failure is FileSystemException) {
        throw ApuPowerException(
          'Could not apply APU power limits: ${failure.message}',
        );
      }
      throw ApuPowerException('Could not apply APU power limits: $failure');
    }
  }

  Future<void> _rollback(
    List<String> changed,
    Map<String, String> originals,
  ) async {
    for (final path in changed.reversed) {
      final original = originals[path];
      if (original == null) continue;
      try {
        await _fs.write(path, original);
      } on Object {
        // Best-effort rollback: keep restoring remaining attributes.
      }
    }
  }

  Future<void> _applyRyzenadj(ApuPowerLimits limits) async {
    final argv = <String>[
      'ryzenadj',
      if (limits.splWatts != null) '--stapm-limit=${limits.splWatts! * 1000}',
      if (limits.spptWatts != null) '--slow-limit=${limits.spptWatts! * 1000}',
      if (limits.fpptWatts != null) '--fast-limit=${limits.fpptWatts! * 1000}',
      if (limits.thermalLimitC != null) '--tctl-temp=${limits.thermalLimitC}',
    ];
    if (argv.length == 1) return;

    try {
      await _runCommand.checked(argv);
    } on CommandException catch (e) {
      throw ApuPowerException('ryzenadj failed: ${e.message}');
    } on Object catch (e) {
      throw ApuPowerException('ryzenadj failed: $e');
    }
  }

  @override
  Future<void> dispose() async {}
}
