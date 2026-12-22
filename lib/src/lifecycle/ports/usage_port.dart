// Contrat de lecture de ce qu'une application consomme. L'implémentation Linux
// est dans `lifecycle/linux/`.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';

/// One reading of what an application has used.
@immutable
class ProcessUsage {
  const ProcessUsage({required this.cpuTime, this.memoryBytes});

  /// Processor time spent since the application started, all processors added.
  final Duration cpuTime;

  /// Memory the application holds, file cache it can give back left out; null
  /// when the system does not count it.
  final int? memoryBytes;
}

abstract interface class UsagePort {
  /// The processors [ProcessUsage.cpuTime] is shared between.
  int get processorCount;

  /// Null when the application of [scope] is not accounted apart.
  Future<ProcessUsage?> read(ProcessScope scope);
}

class UnsupportedUsage implements UsagePort {
  const UnsupportedUsage();

  @override
  int get processorCount => 1;

  @override
  Future<ProcessUsage?> read(ProcessScope scope) async => null;
}
