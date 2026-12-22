import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_routes.dart';

import '../data/patron_gateway.dart';

/// Null audience means not verified yet. The UI never treats that as a guest.
class PatronSession {
  final PatronAudience? audience;
  final String? userId;
  final bool failed;
  final int revision;
  const PatronSession(this.audience, this.userId, this.failed, this.revision);
}

/// Each mounted entry/view verifies the session before showing invitations.
/// Discard all late results on sign-out, sign-in or session stream failure.
class PatronSessionBoundary extends StatefulWidget {
  final PatronGateway gateway;
  final Widget Function(BuildContext, PatronSession, VoidCallback) builder;

  const PatronSessionBoundary({
    super.key,
    required this.gateway,
    required this.builder,
  });

  @override
  State<PatronSessionBoundary> createState() => _PatronSessionBoundaryState();
}

class _PatronSessionBoundaryState extends State<PatronSessionBoundary> {
  StreamSubscription<String?>? _subscription;
  PatronSession _session = const PatronSession(null, null, false, 0);
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    _verify();
  }

  @override
  void didUpdateWidget(covariant PatronSessionBoundary oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.gateway, widget.gateway)) {
      _revision++;
      _subscription?.cancel();
      _subscription = null;
      _verify();
    }
  }

  void _streamFailed(PatronGateway gateway) {
    if (!mounted || !identical(widget.gateway, gateway)) return;
    _subscription?.cancel();
    _subscription = null;
    setState(() => _session = PatronSession(null, null, true, ++_revision));
  }

  Future<void> _verify() async {
    if (!mounted) return;
    final revision = ++_revision;
    final gateway = widget.gateway;
    setState(() => _session = PatronSession(null, null, false, revision));
    try {
      await gateway.initialize();
      if (!mounted || revision != _revision) return;
      _subscription ??= gateway.sessionChanges.listen(
        (_) => _verify(),
        onError: (Object _, StackTrace __) => _streamFailed(gateway),
        onDone: () => _streamFailed(gateway),
      );

      final id = gateway.userId;
      final anonymous = gateway.isAnonymous;
      final audience = await gateway.readPatronAudience();
      if (!mounted || revision != _revision) return;
      if (gateway.userId != id || gateway.isAnonymous != anonymous ||
          (id == null && audience != PatronAudience.guest) ||
          (id != null && audience == PatronAudience.guest) ||
          (anonymous && audience != PatronAudience.student)) {
        throw StateError('Session changed');
      }
      setState(() => _session = PatronSession(audience, id, false, revision));
    } catch (_) {
      if (!mounted || revision != _revision) return;
      setState(() => _session = PatronSession(null, null, true, revision));
    }
  }

  @override
  void dispose() {
    _revision++;
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    // Even during a pending auth notification, suppress a stale account.
    if (session.audience != null &&
        (session.userId != widget.gateway.userId ||
         (widget.gateway.isAnonymous && session.audience != PatronAudience.student))) {
      return widget.builder(context, PatronSession(null, null, false, _revision), _verify);
    }
    return widget.builder(context, session, _verify);
  }
}

/// Compact invitation, shown only after determining the audience.
class PatronCoffeeButton extends StatelessWidget {
  final PatronGateway gateway;
  final VoidCallback onOpen;

  final bool showTooltip;

  const PatronCoffeeButton({
    super.key, required this.gateway, required this.onOpen,
    this.showTooltip = false,
  });

  @override
  Widget build(BuildContext context) => PatronSessionBoundary(
    gateway: gateway,
    builder: (context, session, _) {
      if (session.audience != PatronAudience.guest &&
          session.audience != PatronAudience.account) {
        return const SizedBox.shrink();
      }
      final colors = Theme.of(context).colorScheme;
      return Semantics(
        label: showTooltip ? null : 'Colaborar con ANALIZA',
        child: IconButton.filled(
          key: const ValueKey('patron-coffee-entry'),
          tooltip: showTooltip ? 'Colaborar con ANALIZA' : null,
          icon: const Icon(Icons.local_cafe_outlined),
          style: IconButton.styleFrom(
            backgroundColor: colors.primary,
            foregroundColor: colors.onPrimary,
            minimumSize: const Size(48, 48),
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
          onPressed: () {
            if (gateway.userId == session.userId && !gateway.isAnonymous) onOpen();
          },
        ),
      );
    },
  );
}

// Installed by the router, not by the technical diagnostics strip.
class PatronHeaderScope extends InheritedWidget {
  final PatronGateway? gateway;
  const PatronHeaderScope({super.key, required this.gateway, required super.child});

  static PatronGateway? gatewayOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PatronHeaderScope>()?.gateway;

  @override
  bool updateShouldNotify(PatronHeaderScope oldWidget) =>
      !identical(gateway, oldWidget.gateway);
}

class PatronHeaderAction extends StatelessWidget {
  const PatronHeaderAction({super.key});

  @override
  Widget build(BuildContext context) {
    final gateway = PatronHeaderScope.gatewayOf(context);
    if (gateway == null) return const SizedBox.shrink();
    return PatronCoffeeButton(
      gateway: gateway,
      showTooltip: true,
      onOpen: () => context.go(AppRoutes.patrons),
    );
  }
}
