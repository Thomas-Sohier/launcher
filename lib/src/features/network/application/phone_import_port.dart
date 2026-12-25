// Contract of the import from a phone: a page of this machine, opened by the
// phone through a link, that hands over one WireGuard configuration.
//
// Platform implementations live next to this file and are selected in
// `providers/network_providers.dart`.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/features/network/application/network_exception.dart';

abstract interface class PhoneImportPort {
  /// Puts the page up while listened to, and gives its link once it can be
  /// opened. The page works once: it is gone after [submit] accepts something.
  /// Fails with a [NetworkException].
  Stream<String> open({
    required PhoneImportTexts texts,
    required PhoneSubmit submit,
  });
}

/// What the phone sent, judged by the application; nothing is trusted yet.
typedef PhoneSubmit =
    PhoneReply Function({required String name, required String config});

/// The answer shown on the phone, already translated.
@immutable
class PhoneReply {
  const PhoneReply.accepted(this.message) : accepted = true;

  /// The phone can correct and send again.
  const PhoneReply.refused(this.message) : accepted = false;

  final bool accepted;
  final String message;
}

/// The page's own words, already translated.
@immutable
class PhoneImportTexts {
  const PhoneImportTexts({
    required this.language,
    required this.title,
    required this.intro,
    required this.file,
    required this.content,
    required this.name,
    required this.nameHint,
    required this.send,
    required this.unreachable,
  });

  /// Language code of the page (`fr`).
  final String language;
  final String title;
  final String intro;

  /// Labels of the file, the pasted text and the tunnel's name.
  final String file;
  final String content;
  final String name;
  final String nameHint;
  final String send;

  /// Shown when the page no longer answers.
  final String unreachable;
}

/// Platforms without a backend.
class UnsupportedPhoneImport implements PhoneImportPort {
  const UnsupportedPhoneImport();

  @override
  Stream<String> open({
    required PhoneImportTexts texts,
    required PhoneSubmit submit,
  }) => Stream.error(
    const NetworkException('WireGuard cannot be managed on this machine'),
  );
}
