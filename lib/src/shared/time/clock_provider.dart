// Current time, injectable: the status bar clock reads it through this
// provider so tests and captures render a fixed instant.

import 'package:flutter_riverpod/flutter_riverpod.dart';

final clockProvider = Provider<DateTime Function()>((_) => DateTime.now);
