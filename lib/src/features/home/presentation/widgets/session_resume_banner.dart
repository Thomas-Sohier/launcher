import 'package:flutter/material.dart';
import 'package:switch_launcher/src/i18n/strings.dart';

/// Explicit home affordance for a session kept alive by the Guide menu.
class SessionResumeBanner extends StatelessWidget {
  const SessionResumeBanner({
    super.key,
    required this.title,
    required this.remote,
    required this.onResume,
    this.strings = const AppStrings('en'),
  });

  final String title;
  final bool remote;
  final VoidCallback onResume;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.secondary;
    final label = strings.text(remote ? 'Return to stream' : 'Resume');
    return Semantics(
      button: true,
      label: '$label: $title',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const ValueKey('retained-session-banner'),
          onTap: onResume,
          borderRadius: BorderRadius.circular(10),
          child: Ink(
            decoration: BoxDecoration(
              color: const Color(0xF23A3A3A),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: accent.withValues(alpha: .65)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: .35),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  remote ? Icons.cast_connected : Icons.pause_circle,
                  color: accent,
                  size: 30,
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        strings.text('Session active'),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        title,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: theme.colorScheme.onSurface,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        label,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: .72,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Icon(Icons.play_arrow, color: accent),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
