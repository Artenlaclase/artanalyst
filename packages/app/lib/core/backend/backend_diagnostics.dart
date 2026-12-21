import 'package:flutter/material.dart';

import 'backend_config.dart';
import 'backend_probe.dart';

/// Development-only indicator; hidden completely on a normal build.
class BackendDiagnostics extends StatefulWidget {
  final BackendConfig config;
  final Widget child;
  final IdentityReader reader;

  const BackendDiagnostics({
    super.key,
    required this.config,
    required this.child,
    this.reader = readSupabaseIdentities,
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
    return Column(
      children: [
        Material(
          color: color,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
              child: Row(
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
                  // MaterialApp.router.builder is above the Navigator's
                  // Overlay. Do not use Tooltip here; retain a semantic label
                  // and an explicit visible action that needs no Overlay.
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
                ],
              ),
            ),
          ),
        ),
        Expanded(child: widget.child),
      ],
    );
  }
}
