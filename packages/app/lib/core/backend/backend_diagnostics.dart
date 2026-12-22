import 'package:flutter/material.dart';

import 'backend_config.dart';
import 'backend_probe.dart';

/// Development-only indicator; hidden completely on a normal build.
class BackendDiagnostics extends StatefulWidget {
  final BackendConfig config;
  final Widget child;
  final IdentityReader reader;
  final VoidCallback? onOpenAccount;
  final Widget? patronAction;

  const BackendDiagnostics({
    super.key,
    required this.config,
    required this.child,
    this.reader = readSupabaseIdentities,
    this.onOpenAccount,
    this.patronAction,
  });

  @override
  State<BackendDiagnostics> createState() => _BackendDiagnosticsState();
}

class _BackendDiagnosticsState extends State<BackendDiagnostics> {
  BackendProbeResult? _result;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    if (widget.config.status != BackendConfigStatus.disabled) {
      _check();
    }
  }

  Future<void> _check() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _result = null;
    });
    final result = await checkBackend(widget.config, reader: widget.reader);
    if (!mounted) return;
    setState(() {
      _checking = false;
      _result = result;
    });
  }

  String get _message {
    if (_checking) return 'Supabase local · Comprobando identidades…';
    switch (_result?.status) {
      case BackendProbeStatus.verified:
        return 'Última comprobación: Supabase local · 35/35 identidades verificadas';
      case BackendProbeStatus.inconsistent:
        return 'Identidades no coinciden: ${_result!.matched}/35 verificadas · Catálogo local disponible';
      case BackendProbeStatus.unavailable:
        return 'Supabase no disponible · Catálogo local disponible';
      case BackendProbeStatus.invalid:
        return 'Configuración de Supabase local inválida · Catálogo local disponible';
      case null:
        return 'Supabase local · Sin comprobar';
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.config.status == BackendConfigStatus.disabled) return widget.child;
    final theme = Theme.of(context);
    final verified = _result?.status == BackendProbeStatus.verified;
    final color = verified || _checking
        ? theme.colorScheme.secondaryContainer
        : theme.colorScheme.errorContainer;
    final foreground = verified || _checking
        ? theme.colorScheme.onSecondaryContainer
        : theme.colorScheme.onErrorContainer;
    return LayoutBuilder(
      builder: (context, constraints) {
        // Measure the actual available width, not the platform screen size.
        // Enlarged text needs a wider breakpoint as well.
        final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final compact = constraints.maxWidth <
            (widget.patronAction == null ? 560 : 820) * textScale;
        final status = Row(
          children: [
            Icon(
              verified ? Icons.cloud_done_outlined : Icons.cloud_outlined,
              color: foreground,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _message,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        );
        final actions = <Widget>[
          if (widget.patronAction != null) widget.patronAction!,
          if (widget.onOpenAccount != null)
            TextButton(
              key: const ValueKey('backend-account'),
              onPressed: widget.onOpenAccount,
              style: TextButton.styleFrom(foregroundColor: foreground),
              child: const Text('Cuenta'),
            ),
          // MaterialApp.router.builder is above the Navigator's Overlay.
          // Keep the accessible label without introducing a Tooltip.
          Semantics(
            label: 'Comprobar Supabase de nuevo',
            child: TextButton(
              key: const ValueKey('backend-retry'),
              onPressed: _checking ||
                      widget.config.status != BackendConfigStatus.ready
                  ? null
                  : _check,
              style: TextButton.styleFrom(foregroundColor: foreground),
              child: const Icon(Icons.refresh),
            ),
          ),
        ];
        final content = compact
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Keep controls visible even when the status must scroll.
                  Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: actions,
                  ),
                  status,
                ],
              )
            : Row(
                children: [
                  Expanded(child: status),
                  ...actions,
                ],
              );

        return Column(
          children: [
            Material(
              color: color,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  // Reserve the majority of the viewport for the Navigator.
                  // In short windows the complete status remains scrollable.
                  maxHeight: constraints.maxHeight * 0.45,
                ),
                child: SafeArea(
                  bottom: false,
                  child: SingleChildScrollView(
                    primary: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 2,
                      ),
                      child: content,
                    ),
                  ),
                ),
              ),
            ),
            Expanded(child: widget.child),
          ],
        );
      },
    );
  }
}
