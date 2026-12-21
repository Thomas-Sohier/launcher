// UI state of the tile Options menu: `null` means "closed". The menu lives in
// the shared modal slot; this is its read-only view for the widget.

import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

final optionsMenuProvider = modalSliceProvider<OptionsMenuState>();
