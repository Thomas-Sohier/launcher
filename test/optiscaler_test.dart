import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/enhancements/application/linux_optiscaler.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/optiscaler.dart';

void main() {
  const preySpec = ApplicationLaunchSpec(
    executable: '/usr/bin/umu-run',
    arguments: ['/games/Prey/Binaries/Danielle/x64/Release/Prey.exe'],
    cwd: '/games/Prey/Binaries/Danielle/x64/Release',
  );

  test(
    'candidateIniPaths checks workingDirectory, exe dir and umu-run arg',
    () {
      final paths = LinuxOptiscaler.candidateIniPaths(preySpec);
      expect(paths, [
        '/games/Prey/Binaries/Danielle/x64/Release/OptiScaler.ini',
        '/usr/bin/OptiScaler.ini',
      ]);
    },
  );

  test('candidateIniPaths finds exe dir when workingDirectory is omitted', () {
    const spec = ApplicationLaunchSpec(
      executable: '/usr/bin/umu-run',
      arguments: ['/games/Prey/Prey.exe'],
    );
    expect(
      LinuxOptiscaler.candidateIniPaths(spec),
      contains('/games/Prey/OptiScaler.ini'),
    );
  });

  test('applyOptiscalerIni updates only managed keys in target sections and '
      'keeps CRLF, comments and unmanaged keys', () {
    const raw =
        '; Top comment\r\n'
        '[Upscalers]\r\n'
        'Dx11Upscaler=auto\r\n'
        'Dx12Upscaler=auto\r\n'
        '[RCAS]\r\n'
        '# Keep this comment\r\n'
        'Enabled=auto\r\n'
        '[OutputScaling]\r\n'
        'Enabled=true\r\n'
        'Multiplier=1.5\r\n'
        '[FrameGen]\r\n'
        'Enabled=false\r\n'
        '[Sharpness]\r\n'
        'OverrideSharpness=auto\r\n'
        'Sharpness=0.5\r\n'
        '[Menu]\r\n'
        'OverlayMenu=auto\r\n'
        'LoadReshade=true\r\n';
    final updated = LinuxOptiscaler.applyOptiscalerIni(raw, const {
      (section: 'Upscalers', key: 'Dx11Upscaler'): 'fsr31',
      (section: 'Upscalers', key: 'Dx12Upscaler'): 'fsr31',
      (section: 'Upscalers', key: 'VulkanUpscaler'): 'fsr31',
      (section: 'RCAS', key: 'Enabled'): 'false',
      (section: 'Sharpness', key: 'OverrideSharpness'): 'true',
      (section: 'Sharpness', key: 'Sharpness'): '0.6',
      (section: 'Menu', key: 'OverlayMenu'): 'false',
      (section: 'Menu', key: 'ShowFps'): 'true',
      (section: 'CAS', key: 'Enabled'): 'true',
    });
    expect(
      updated,
      '; Top comment\r\n'
      '[Upscalers]\r\n'
      'Dx11Upscaler=fsr31\r\n'
      'Dx12Upscaler=fsr31\r\n'
      'VulkanUpscaler=fsr31\r\n'
      '[RCAS]\r\n'
      '# Keep this comment\r\n'
      'Enabled=false\r\n'
      '[OutputScaling]\r\n'
      'Enabled=true\r\n'
      'Multiplier=1.5\r\n'
      '[FrameGen]\r\n'
      'Enabled=false\r\n'
      '[Sharpness]\r\n'
      'OverrideSharpness=true\r\n'
      'Sharpness=0.6\r\n'
      '[Menu]\r\n'
      'OverlayMenu=false\r\n'
      'LoadReshade=true\r\n'
      'ShowFps=true\r\n'
      '\r\n'
      '[CAS]\r\n'
      'Enabled=true\r\n',
    );
  });

  test('readOptiscalerIni parses sections and ignores comments', () {
    const raw =
        '; comment\n'
        '# another comment\n'
        '[Upscalers]\n'
        'Dx11Upscaler=fsr31\n'
        '\n'
        '[OutputScaling]\n'
        'Enabled=false\n'
        '[RCAS]\n'
        'Enabled=true\n';
    expect(LinuxOptiscaler.readOptiscalerIni(raw), {
      (section: 'Upscalers', key: 'Dx11Upscaler'): 'fsr31',
      (section: 'OutputScaling', key: 'Enabled'): 'false',
      (section: 'RCAS', key: 'Enabled'): 'true',
    });
  });

  test('iniUpdates maps all options and leaves auto options untouched', () {
    expect(LinuxOptiscaler.iniUpdates(const EnhancementValues()), isEmpty);
    expect(
      LinuxOptiscaler.iniUpdates(
        const EnhancementValues({
          'optiscaler_upscaler': 'fsr31_12',
          'optiscaler_ratio': '1.5',
          'optiscaler_sharpness': 'off',
          'optiscaler_frame_gen': 'nofg',
          'optiscaler_output_scaling': '1.25',
          'optiscaler_cas': 'on',
          'optiscaler_mipmap_bias': '-1.0',
          'optiscaler_overlay': 'on',
          'optiscaler_show_fps': 'on',
        }),
      ),
      {
        (section: 'Upscalers', key: 'Dx11Upscaler'): 'fsr31_12',
        (section: 'Upscalers', key: 'Dx12Upscaler'): 'fsr31',
        (section: 'Upscalers', key: 'VulkanUpscaler'): 'fsr31',
        (section: 'UpscaleRatio', key: 'UpscaleRatioOverrideEnabled'): 'true',
        (section: 'UpscaleRatio', key: 'UpscaleRatioOverrideValue'): '1.5',
        (section: 'Sharpness', key: 'OverrideSharpness'): 'false',
        (section: 'RCAS', key: 'Enabled'): 'false',
        (section: 'FrameGen', key: 'FGType'): 'nofg',
        (section: 'OutputScaling', key: 'Enabled'): 'true',
        (section: 'OutputScaling', key: 'Multiplier'): '1.25',
        (section: 'CAS', key: 'Enabled'): 'true',
        (section: 'Upscalers', key: 'MipmapBiasOverride'): '-1.0',
        (section: 'Menu', key: 'OverlayMenu'): 'true',
        (section: 'Menu', key: 'ShowFps'): 'true',
      },
    );
  });

  test('obstacle reports missing OptiScaler.ini', () async {
    final port = LinuxOptiscaler(exists: (_) async => false);
    expect(
      await port.obstacle(preySpec, const EnhancementValues()),
      'OptiScaler is not installed for this game',
    );

    final installed = LinuxOptiscaler(
      exists: (path) async =>
          path.endsWith('Prey/Binaries/Danielle/x64/Release/OptiScaler.ini'),
    );
    expect(
      await installed.obstacle(preySpec, const EnhancementValues()),
      isNull,
    );
  });

  test('prepare writes updated ini and translates FileSystemException', () async {
    String? writtenPath;
    String? writtenContent;
    final port = LinuxOptiscaler(
      exists: (path) async => path.contains('Prey'),
      read: (_) async =>
          '[Upscalers]\nDx11Upscaler=auto\nDx12Upscaler=auto\nLoadReshade=true\n',
      write: (path, content) async {
        writtenPath = path;
        writtenContent = content;
      },
    );

    await port.prepare(
      preySpec,
      const EnhancementValues({'optiscaler_upscaler': 'fsr31'}),
    );
    expect(
      writtenPath,
      '/games/Prey/Binaries/Danielle/x64/Release/OptiScaler.ini',
    );
    expect(
      writtenContent,
      '[Upscalers]\nDx11Upscaler=fsr31\nDx12Upscaler=fsr31\nLoadReshade=true\nVulkanUpscaler=fsr31\n',
    );

    final failing = LinuxOptiscaler(
      exists: (_) async => true,
      read: (_) async => throw const FileSystemException('denied'),
    );
    expect(
      () => failing.prepare(
        preySpec,
        EnhancementValues({optiscalerUpscaler.key: 'xess'}),
      ),
      throwsA(isA<EnhancementException>()),
    );
  });
}
