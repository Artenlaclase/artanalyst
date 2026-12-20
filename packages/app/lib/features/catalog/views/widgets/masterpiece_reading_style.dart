import 'package:flutter/material.dart';

/// Estilos locales de lectura: no cambian el tema global ni el semáforo legal.
class MasterpieceTitle extends StatelessWidget {
  final String text;

  const MasterpieceTitle(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.titleLarge?.copyWith(
        fontSize: 23,
        fontWeight: FontWeight.w700,
        height: 1.25,
        color: theme.colorScheme.onSurface,
      ),
    );
  }
}

class MasterpieceHeading extends StatelessWidget {
  final String text;
  final Color? color;

  const MasterpieceHeading(this.text, {super.key, this.color});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.titleLarge?.copyWith(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        height: 1.3,
        color: color ?? theme.colorScheme.onSurface,
      ),
    );
  }
}

class MasterpieceBody extends StatelessWidget {
  final String text;
  final Color? color;
  final bool question;

  const MasterpieceBody(this.text, {super.key, this.color, this.question = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.bodyLarge?.copyWith(
        fontSize: 16,
        height: 1.55,
        fontWeight: question ? FontWeight.w600 : FontWeight.w400,
        color: color ?? theme.colorScheme.onSurface,
      ),
    );
  }
}

class MasterpieceMetadataItem extends StatelessWidget {
  final String label;
  final String value;

  const MasterpieceMetadataItem(this.label, this.value, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelLarge?.copyWith(
            fontSize: 13,
            height: 1.35,
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 5),
        MasterpieceBody(value),
      ],
    );
  }
}

/// En ventanas amplias aprovecha dos columnas; con texto ampliado o poco
/// espacio vuelve a una lectura vertical sin truncar los datos.
class MasterpieceMetadata extends StatelessWidget {
  final List<MasterpieceMetadataItem> items;

  const MasterpieceMetadata({super.key, required this.items});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
            final paired = constraints.maxWidth >= 600 && scale <= 1.3;
            return Wrap(
              spacing: 24,
              runSpacing: 16,
              children: [
                for (var i = 0; i < items.length; i++)
                  SizedBox(
                    width: paired && !(i == items.length - 1 && i.isEven)
                        ? (constraints.maxWidth - 24) / 2
                        : constraints.maxWidth,
                    child: items[i],
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

enum MasterpiecePanelKind { question, context, hint, correction, rights }

/// El color distingue la función pedagógica, no la situación jurídica.
/// La etiqueta legal de la obra conserva su significado por separado.
class MasterpiecePanel extends StatelessWidget {
  final String title;
  final String body;
  final MasterpiecePanelKind kind;
  final Widget? action;

  const MasterpiecePanel({
    super.key,
    required this.title,
    required this.body,
    required this.kind,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final Color background;
    final Color foreground;
    switch (kind) {
      case MasterpiecePanelKind.context:
        background = colors.primaryContainer;
        foreground = colors.onPrimaryContainer;
        break;
      case MasterpiecePanelKind.hint:
        background = colors.secondaryContainer;
        foreground = colors.onSecondaryContainer;
        break;
      case MasterpiecePanelKind.correction:
        background = colors.tertiaryContainer;
        foreground = colors.onTertiaryContainer;
        break;
      case MasterpiecePanelKind.question:
        background = colors.surfaceContainerLow;
        foreground = colors.onSurface;
        break;
      case MasterpiecePanelKind.rights:
        background = colors.surfaceContainerHighest;
        foreground = colors.onSurface;
        break;
    }
    final isQuestion = kind == MasterpiecePanelKind.question;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: background,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontSize: isQuestion ? 17 : 18,
              height: 1.35,
              fontWeight: FontWeight.w700,
              color: isQuestion ? colors.primary : foreground,
            ),
          ),
          const SizedBox(height: 8),
          MasterpieceBody(body, color: foreground, question: isQuestion),
          if (action != null) ...[
            const SizedBox(height: 12),
            action!,
          ],
        ],
      ),
    );
  }
}

/// Acción flexible: el texto conserva su tamaño y puede ocupar varias líneas.
class MasterpieceLinkButton extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;
  final bool primary;

  const MasterpieceLinkButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.primary = false,
  });

  @override
  Widget build(BuildContext context) {
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.open_in_new, size: 18),
        const SizedBox(width: 8),
        Flexible(child: Text(label, textAlign: TextAlign.start)),
      ],
    );
    final padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 12);
    if (primary) {
      return FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(padding: padding, minimumSize: const Size(0, 48)),
        child: child,
      );
    }
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(padding: padding, minimumSize: const Size(0, 48)),
      child: child,
    );
  }
}
