// Pieces shared by the Connections and System pages: tables of readings and
// the sentence in place of a list.

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/settings/presentation/grouped_list.dart';

/// A name and its value, at both ends of a line of a table.
class ReadingLine extends StatelessWidget {
  const ReadingLine({
    super.key,
    required this.label,
    required this.value,
    required this.first,
    required this.last,
    this.figure = false,
    this.focused = false,
  });

  final String label;
  final String value;

  /// Fixed width digits: an address, a size, a speed.
  final bool figure;
  final bool first;
  final bool last;
  final bool focused;

  @override
  Widget build(BuildContext context) {
    final style = context.style.connections;
    return GroupedLine(
      padding: style.tableLinePadding,
      first: first,
      last: last,
      focused: focused,
      child: Row(
        children: [
          Text(label, style: style.tableLabel),
          SizedBox(width: style.tableGap),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: figure ? style.tableFigure : style.tableValue,
            ),
          ),
        ],
      ),
    );
  }
}

/// A sentence in place of a list that is off or empty.
class CardMessage extends StatelessWidget {
  const CardMessage(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final style = context.style.connections;
    return Container(
      padding: style.messagePadding,
      decoration: style.listCard,
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: style.tableLabel,
      ),
    );
  }
}
