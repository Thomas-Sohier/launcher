// Contract: the store's own full-screen interface (Steam Big Picture), opened
// from the dock like any application.

import 'package:switch_launcher/src/domain/catalog_application.dart';

abstract interface class BigPicturePort {
  /// What opens it, or null when the store is not installed or no account
  /// signed in on this machine. Never throws.
  Future<CatalogApplication?> application();
}

/// Hosts without a store client: no button.
class UnsupportedBigPicture implements BigPicturePort {
  const UnsupportedBigPicture();

  @override
  Future<CatalogApplication?> application() async => null;
}
