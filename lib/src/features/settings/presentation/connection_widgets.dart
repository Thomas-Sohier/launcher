// Pieces shared by the Connections and System pages: lines of a grouped card,
// tables of readings, second lines cut by dots.

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';

/// A line of a grouped card: its rule, and its focus over the corners of the
/// card.
class CardLine extends StatelessWidget {
  const CardLine({
    super.key,
    required this.padding,
    required this.first,
    required this.last,
    this.focused = false,
    required this.child,
  });

  final EdgeInsets padding;
  final bool first;
  final bool last;
  final bool focused;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Padding(padding: padding, child: child),
      if (!last) const Positioned(left: 0, right: 0, bottom: 0, child: Rule()),
      if (focused)
        Positioned.fill(
          child: DecoratedBox(
            decoration: context.style.surfaces.consoleGroupRow(
              focused: true,
              first: first,
              last: last,
            ),
          ),
        ),
    ],
  );
}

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
    return CardLine(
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

/// Pieces of a second line, cut by faint dots.
class DottedLine extends StatelessWidget {
  const DottedLine(this.parts, {super.key});

  final List<Widget> parts;

  @override
  Widget build(BuildContext context) {
    final style = context.style.connections;
    return Wrap(
      spacing: style.metaGap,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final (index, part) in parts.indexed) ...[
          if (index > 0) Text('·', style: style.dot),
          part,
        ],
      ],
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
