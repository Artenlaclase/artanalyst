import 'dart:math' as math;
import 'package:flutter/material.dart';

/// A bounded reference image above an independently scrolling analysis guide.
/// The guide is never replaced when the full viewer is opened.
class MobileAnalysisPane extends StatelessWidget {
  final Widget preview;
  final Widget guide;
  final bool canDisplay;
  final VoidCallback onExpand;

  const MobileAnalysisPane({
    super.key,
    required this.preview,
    required this.guide,
    required this.canDisplay,
    required this.onExpand,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final height = constraints.maxHeight;
          // Reserve space for the header and the questions even with the keyboard open.
          final previewHeight = math.max(0.0,
              math.min(240.0, math.min(height * 0.36, height - 144.0)));
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (height >= 96) ...[
                SizedBox(
                  height: 48,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            canDisplay ? 'Obra de referencia' : 'Reproducción restringida',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                        ),
                        TextButton.icon(
                          onPressed: onExpand,
                          icon: Icon(canDisplay ? Icons.zoom_out_map : Icons.info_outline, size: 18),
                          label: Text(canDisplay ? 'Ampliar' : 'Ver ficha'),
                        ),
                      ],
                    ),
                  ),
                ),
                if (previewHeight > 0)
                  SizedBox(
                    key: const ValueKey('mobile-reference'),
                    height: previewHeight,
                    child: ColoredBox(
                      color: Theme.of(context).colorScheme.surfaceContainerHighest,
                      child: preview,
                    ),
                  ),
                const Divider(height: 1),
              ],
              Expanded(
                child: SingleChildScrollView(
                  key: const ValueKey('mobile-guide-scroll'),
                  child: guide,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
