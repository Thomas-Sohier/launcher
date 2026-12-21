// Commandes système courtes : argv fixe, jamais de shell. Seul endroit qui dit
// ce qu'est un échec ; chaque backend le traduit dans le type de son contrat.

import 'dart:io';

/// Exécute une commande jusqu'à sa fin (`Process.run`, faux en test).
typedef CommandRunner =
    Future<ProcessResult> Function(String executable, List<String> arguments);

/// La commande n'a pas pu être lancée ou a rendu un code non nul.
class CommandException implements Exception {
  const CommandException(this.message);

  /// Raison donnée par le système, sans le nom de la commande.
  final String message;

  @override
  String toString() => message;
}

extension CheckedCommand on CommandRunner {
  /// Sortie standard de [argv] ; lève [CommandException] en cas d'échec.
  Future<String> checked(List<String> argv) async {
    final ProcessResult result;
    try {
      result = await this(argv.first, argv.sublist(1));
    } on ProcessException catch (e) {
      throw CommandException(e.message);
    }
    if (result.exitCode != 0) {
      final reason = '${result.stderr}'.trim();
      throw CommandException(
        reason.isEmpty ? 'exit code ${result.exitCode}' : reason,
      );
    }
    return '${result.stdout}';
  }
}
