import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/access_policy.dart';
import '../../../core/router/app_routes.dart';
import '../data/access_resolver.dart';
import '../data/patron_gateway.dart';
import '../data/teacher_access_gateway.dart';
import 'account_presentation.dart';

typedef EducationAccessBuilder = Widget Function(
  BuildContext context, AccessSnapshot snapshot, VoidCallback retry,
);

/// A route-local read of the centralized policy. The checking state is
/// intentionally locked; only a current verified entitlement opens content.
class EducationAccessBoundary extends StatefulWidget {
  final AccessReadGateway gateway;
  final EducationAccessBuilder builder;

  const EducationAccessBoundary({
    super.key, required this.gateway, required this.builder,
  });

  @override
  State<EducationAccessBoundary> createState() => _EducationAccessBoundaryState();
}

class _EducationAccessBoundaryState extends State<EducationAccessBoundary>
    with WidgetsBindingObserver {
  late AccessResolver _resolver;
  StreamSubscription<String?>? _subscription;
  Timer? _expiry;
  AccessSnapshot _snapshot = AccessSnapshot.checking;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _resolver = AccessResolver(widget.gateway);
    _verify();
  }

  @override
  void didUpdateWidget(covariant EducationAccessBoundary oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.gateway, widget.gateway)) {
      _invalidate();
      _resolver = AccessResolver(widget.gateway);
      _verify();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _verify();
  }

  void _invalidate() {
    _revision++;
    _resolver.invalidate();
    _expiry?.cancel();
    _expiry = null;
    _subscription?.cancel();
    _subscription = null;
  }

  void _streamFailed(AccessReadGateway gateway) {
    if (!mounted || !identical(gateway, widget.gateway)) return;
    _invalidate();
    setState(() => _snapshot = AccessSnapshot.unavailable);
  }

  Future<void> _verify() async {
    if (!mounted) return;
    final revision = ++_revision;
    final gateway = widget.gateway;
    _resolver.invalidate();
    _expiry?.cancel();
    _expiry = null;
    setState(() => _snapshot = AccessSnapshot.checking);
    try {
      await gateway.initialize();
      if (!mounted || revision != _revision) return;
      _subscription ??= gateway.sessionChanges.listen(
        (_) => _verify(),
        onError: (Object _, StackTrace __) => _streamFailed(gateway),
        onDone: () => _streamFailed(gateway),
      );
      final snapshot = await _resolver.resolve().timeout(const Duration(seconds: 15));
      if (!mounted || revision != _revision) return;
      if (snapshot.mode == AccessMode.unavailable ||
          snapshot.mode == AccessMode.checking ||
          snapshot.userId != gateway.userId ||
          snapshot.isAnonymous != gateway.isAnonymous) {
        setState(() => _snapshot = AccessSnapshot.unavailable);
        return;
      }
      final until = snapshot.activeUntil;
      if (until != null) {
        final remaining = until.difference(DateTime.now());
        if (remaining <= Duration.zero) {
          setState(() => _snapshot = AccessSnapshot.unavailable);
          return;
        }
        // Avoid exceeding browsers' maximum timeout for a 30-day period.
        const maximumDelay = Duration(days: 1);
        _expiry = Timer(remaining > maximumDelay ? maximumDelay : remaining, _verify);
      }
      setState(() => _snapshot = snapshot);
    } catch (_) {
      if (!mounted || revision != _revision) return;
      _resolver.invalidate();
      setState(() => _snapshot = AccessSnapshot.unavailable);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _invalidate();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    // A changed identity or locally expired entitlement must not keep
    // displaying a previously allowed area while callbacks are pending.
    final until = snapshot.activeUntil;
    final current = snapshot.mode == AccessMode.checking ||
        snapshot.mode == AccessMode.unavailable ||
        (snapshot.userId == widget.gateway.userId &&
          snapshot.isAnonymous == widget.gateway.isAnonymous &&
          (until == null || until.isAfter(DateTime.now())));
    return widget.builder(context,
      current ? snapshot : AccessSnapshot.unavailable, _verify);
  }
}

const educationPolicy = AccessPolicy();

/// Content is constructed only if the central policy allows this feature.
class EducationalAreaGate extends StatelessWidget {
  final AccessReadGateway? gateway;
  final AccessFeature feature;
  final WidgetBuilder content;
  final String title;

  const EducationalAreaGate({
    super.key, required this.gateway, required this.feature,
    required this.title, required this.content,
  });

  @override
  Widget build(BuildContext context) {
    final reader = gateway;
    if (reader == null) return content(context); // existing unconfigured demo
    return EducationAccessBoundary(
      gateway: reader,
      builder: (context, snapshot, retry) {
        final decision = educationPolicy.decide(snapshot, feature);
        return decision == AccessDecision.allowed
            ? content(context)
            : EducationLockedView(
                title: title, feature: feature, snapshot: snapshot,
                gateway: reader, retry: retry,
              );
      },
    );
  }
}

class EducationLockedView extends StatelessWidget {
  final String title;
  final AccessFeature feature;
  final AccessSnapshot snapshot;
  final AccessReadGateway gateway;
  final VoidCallback retry;
  final VoidCallback? onCatalogue;

  const EducationLockedView({
    super.key, required this.title, required this.feature,
    required this.snapshot, required this.gateway, required this.retry, this.onCatalogue,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final decision = educationPolicy.decide(snapshot, feature);
    final checking = snapshot.mode == AccessMode.checking;
    final student = decision == AccessDecision.studentCodeRequired;
    final confirm = decision == AccessDecision.confirmEmail;
    final unavailable = decision == AccessDecision.verificationRequired && !checking;
    final accountOrGuest = decision == AccessDecision.activeAccessRequired &&
        (snapshot.mode == AccessMode.guest || snapshot.mode == AccessMode.account);
    final studentRoute = gateway is TeacherAccessGateway && snapshot.isAnonymous
        ? AppRoutes.studentAccess : AppRoutes.account;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: colors.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                key: const ValueKey('education-locked'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: const EdgeInsets.all(12),
                      child: Icon(Icons.lock_outline_rounded,
                        color: colors.onPrimaryContainer, size: 26),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(title, style: AccountPresentation.heading(context)),
                  const SizedBox(height: 8),
                  Text(checking ? 'Comprobando tu acceso…'
                      : student ? 'Tu acceso estudiantil necesita un código vigente.'
                      : confirm ? 'Verifica tu correo para comprobar tu acceso.'
                      : unavailable ? 'No pudimos verificar tu acceso.'
                      : 'Esta área requiere acceso estudiantil o Mecenas vigente.',
                    style: AccountPresentation.lead(context)),
                  if (checking) ...[
                    const SizedBox(height: 12),
                    const LinearProgressIndicator(),
                  ] else ...[
                    const SizedBox(height: 12),
                    if (student || confirm)
                      FilledButton(
                        onPressed: () => context.go(student ? studentRoute : AppRoutes.account),
                        style: AccountPresentation.primary(context),
                        child: Text(student ? 'Gestionar acceso estudiantil' : 'Ir a Cuenta'),
                      ),
                    if (unavailable)
                      FilledButton.icon(
                        onPressed: retry,
                        style: AccountPresentation.primary(context),
                        icon: const Icon(Icons.refresh),
                        label: const Text('Reintentar'),
                      ),
                    if (accountOrGuest) ...[
                      Text('Entra en tu cuenta para gestionar tu acceso.',
                        style: AccountPresentation.supporting(context)),
                      const SizedBox(height: 8),
                      FilledButton(
                        onPressed: () => context.go(AppRoutes.account),
                        style: AccountPresentation.primary(context),
                        child: const Text('Ir a Cuenta'),
                      ),
                      if (snapshot.mode == AccessMode.guest && gateway is TeacherAccessGateway) ...[
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () => context.go(AppRoutes.studentAccess),
                          style: AccountPresentation.outlined(context),
                          icon: const Icon(Icons.school_outlined),
                          label: const Text('Acceso gratuito con código docente',
                            textAlign: TextAlign.center),
                        ),
                      ],
                      if (gateway is PatronGateway) ...[
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          key: const ValueKey('education-patrons'),
                          onPressed: () {
                            if (gateway.userId == snapshot.userId && !gateway.isAnonymous) {
                              context.go(AppRoutes.patrons);
                            }
                          },
                          style: AccountPresentation.outlined(context),
                          icon: const Icon(Icons.local_cafe_outlined),
                          label: const Text('Conoce cómo ser Mecenas',
                            textAlign: TextAlign.center),
                        ),
                      ],
                    ],
                  ],
                  const SizedBox(height: 12),
                  Divider(height: 1, color: colors.outlineVariant),
                  const SizedBox(height: 12),
                  FilledButton.tonalIcon(
                    onPressed: onCatalogue ?? () => context.go(AppRoutes.catalog),
                    style: AccountPresentation.tonal(context),
                    icon: const Icon(Icons.grid_view_rounded),
                    label: const Text('Volver al catálogo'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
