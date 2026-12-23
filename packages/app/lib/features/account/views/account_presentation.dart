import 'package:flutter/material.dart';

/// A quiet navigation bar for account-related panels. The actual page title
/// is inside the panel, rather than repeated in the top bar.
class AccountBackBar extends StatelessWidget implements PreferredSizeWidget {
  final VoidCallback? onBack;
  final String tooltip;
  final List<Widget> actions;

  const AccountBackBar({
    super.key,
    required this.onBack,
    required this.tooltip,
    this.actions = const [],
  });

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return AppBar(
      automaticallyImplyLeading: false,
      backgroundColor: theme.scaffoldBackgroundColor,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      leadingWidth: 64,
      leading: Center(
        child: IconButton.filledTonal(
          key: const ValueKey('account-panel-back'),
          tooltip: tooltip,
          onPressed: onBack,
          icon: const Icon(Icons.arrow_back_rounded),
          style: IconButton.styleFrom(
            backgroundColor: colors.primaryContainer,
            foregroundColor: colors.onPrimaryContainer,
            minimumSize: const Size(48, 48),
          ),
        ),
      ),
      actions: actions,
    );
  }
}

class AccountPresentation {
  const AccountPresentation._();

  static TextStyle? heading(BuildContext context) {
    final theme = Theme.of(context);
    return theme.textTheme.headlineSmall?.copyWith(
      fontWeight: FontWeight.w700,
      color: theme.colorScheme.onSurface,
    );
  }

  static TextStyle? lead(BuildContext context) {
    final theme = Theme.of(context);
    return theme.textTheme.bodyLarge?.copyWith(
      fontWeight: FontWeight.w600,
      color: theme.colorScheme.onSurface,
    );
  }

  static TextStyle? supporting(BuildContext context) {
    final theme = Theme.of(context);
    return theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
  }

  static TextStyle? section(BuildContext context) {
    final theme = Theme.of(context);
    return theme.textTheme.titleSmall?.copyWith(
      fontWeight: FontWeight.w700,
      color: theme.colorScheme.onSurface,
    );
  }

  static ButtonStyle primary(BuildContext context) => FilledButton.styleFrom(
    minimumSize: const Size(0, 48),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    textStyle: Theme.of(context).textTheme.titleSmall?.copyWith(
      fontWeight: FontWeight.w700,
    ),
  );

  static ButtonStyle outlined(BuildContext context) => OutlinedButton.styleFrom(
    minimumSize: const Size(0, 48),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    textStyle: Theme.of(context).textTheme.titleSmall?.copyWith(
      fontWeight: FontWeight.w600,
    ),
  );

  static ButtonStyle tonal(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return FilledButton.styleFrom(
      backgroundColor: colors.primaryContainer,
      foregroundColor: colors.onPrimaryContainer,
      minimumSize: const Size(0, 48),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      textStyle: Theme.of(context).textTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

/// A compact, readable note with a distinct information hierarchy.
class AccountNote extends StatelessWidget {
  final IconData icon;
  final String? title;
  final String message;
  final String? detail;
  final bool highlighted;

  const AccountNote({
    super.key,
    required this.icon,
    this.title,
    required this.message,
    this.detail,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final foreground = highlighted
        ? colors.onPrimaryContainer
        : colors.onSurfaceVariant;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: highlighted ? colors.primaryContainer : colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: highlighted ? null : Border.all(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: foreground),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (title != null) ...[
                    Text(title!, style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700, color: foreground,
                    )),
                    const SizedBox(height: 4),
                  ],
                  Text(message, style: theme.textTheme.bodyMedium?.copyWith(
                    color: foreground,
                  )),
                  if (detail != null) ...[
                    const SizedBox(height: 4),
                    Text(detail!, style: theme.textTheme.bodySmall?.copyWith(
                      color: foreground,
                    )),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
