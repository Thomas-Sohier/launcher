// The import page while its dialog is on screen: watching the link opens the
// page, letting go of it closes the page.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/network/application/network_exception.dart';
import 'package:switch_launcher/src/features/network/application/phone_import_port.dart';
import 'package:switch_launcher/src/features/network/application/wireguard_config.dart';
import 'package:switch_launcher/src/features/settings/models/phone_import_state.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

/// How long a link can be used.
const phoneImportLifetime = Duration(minutes: 2);

/// The link to scan; null until the page is up.
final phoneImportLinkProvider =
    NotifierProvider.autoDispose<PhoneImportLink, String?>(PhoneImportLink.new);

class PhoneImportLink extends Notifier<String?> {
  // Kept: the phone may still send something once this is disposed.
  late AppStrings _strings;

  bool get _shown => ref.read(modalProvider) is PhoneImportState;

  @override
  String? build() {
    _strings = ref.read(stringsProvider);
    final expiry = Timer(
      phoneImportLifetime,
      () => _giveUp('The link has expired'),
    );
    final page = ref
        .read(phoneImportPortProvider)
        .open(texts: _texts(), submit: _receive)
        .listen(
          (link) => state = link,
          onError: (Object e) => _giveUp(
            e is NetworkException
                ? e.message
                : 'Could not open the page for the phone',
          ),
        );
    ref.onDispose(() {
      expiry.cancel();
      unawaited(page.cancel());
    });
    return null;
  }

  void _giveUp(String reason) {
    if (!ref.mounted || !_shown) return;
    ref.read(modalProvider.notifier).hide();
    ref.read(toastProvider.notifier).error(_strings.text(reason));
  }

  PhoneReply _receive({required String name, required String config}) {
    // Closed on this side while the phone was sending.
    if (!ref.mounted || !_shown) {
      return PhoneReply.refused(_strings.text('The link has expired'));
    }
    final WireGuardConfig received;
    try {
      received = WireGuardConfig.parse(name: name, text: config);
    } on NetworkException catch (e) {
      return PhoneReply.refused(_strings.text(e.message));
    }
    final tunnels = ref.read(wireGuardProvider).tunnels;
    if (tunnels.any((tunnel) => tunnel.name == received.name)) {
      return PhoneReply.refused(
        _strings.text('A tunnel already has this name'),
      );
    }
    ref.read(modalProvider.notifier).show(TunnelConfirmState(received));
    return PhoneReply.accepted(
      _strings.text('Sent. Confirm on the console screen.'),
    );
  }

  PhoneImportTexts _texts() => PhoneImportTexts(
    language: _strings.isFrench ? 'fr' : 'en',
    title: _strings.text('Import a WireGuard tunnel'),
    intro: _strings.text(
      'Choose the .conf file of your VPN, or paste its content.',
    ),
    file: _strings.text('.conf file'),
    content: _strings.text('Content'),
    name: _strings.text('Name of the tunnel'),
    nameHint: _strings.text('15 characters at most, without spaces or accents'),
    send: _strings.text('Send to the console'),
    unreachable: _strings.text(
      'The console no longer answers. Show a new code and scan it again.',
    ),
  );
}
