import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_routes.dart';
import '../../../core/router/catalogue_resume.dart';
import '../data/patron_gateway.dart';
import 'patron_session_boundary.dart';

/// Positive invitation after the first free analysis. The account is always
/// the primary action; Mecenas is informational and requires a verified audience.
class CatalogueContinuationView extends StatelessWidget {
  final String artworkId;
  final VoidCallback? onFirst;
  final VoidCallback onCatalogue;
  final VoidCallback onRetry;

  const CatalogueContinuationView({
    super.key,
    required this.artworkId,
    required this.onFirst,
    required this.onCatalogue,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final gateway = PatronHeaderScope.gatewayOf(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: gateway == null
              ? _panel(context, showPatron: false)
              : PatronSessionBoundary(
                  gateway: gateway,
                  builder: (context, session, retry) {
                    if (session.audience == PatronAudience.guest) {
                      return _panel(context, showPatron: true,
                        stillGuest: () => gateway.userId == null &&
                            !gateway.isAnonymous);
                    }
                    // A stale screen must not offer contributions to students
                    // or continue as though a failed verification were a guest.
                    return _neutral(context, session.failed
                        ? 'No pudimos comprobar tu sesión.'
                        : session.audience == null
                            ? 'Comprobando tu sesión…'
                            : 'Tu sesión ha cambiado.',
                        session.failed ? retry : onRetry);
                  },
                ),
        ),
      ),
    );
  }

  Widget _neutral(BuildContext context, String text, VoidCallback retry) =>
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(text, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: retry,
            child: const Text('Comprobar acceso')),
          _returnButtons(context),
        ],
      );

  Widget _panel(BuildContext context, {required bool showPatron,
      bool Function()? stillGuest}) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    void account(bool register) {
      if (stillGuest != null && !stillGuest()) {
        onRetry();
        return;
      }
      context.go(CatalogueResume.account(artworkId, register: register));
    }
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.center,
              child: Icon(Icons.auto_stories_outlined,
                size: 40, color: colors.primary),
            ),
            const SizedBox(height: 16),
            Text('¡Sigue descubriendo el arte!',
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            Text('Regístrate gratis para continuar analizando las 34 obras de nuestro catálogo.',
              textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
            const SizedBox(height: 8),
            Text('Solicitamos tu correo por seguridad y para evitar el uso malicioso de la aplicación.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant)),
            const SizedBox(height: 20),
            FilledButton(
              key: const ValueKey('continuation-register'),
              onPressed: () => account(true),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 52),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
                textStyle: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700),
              ),
              child: const Text('Crear una cuenta gratuita',
                textAlign: TextAlign.center),
            ),
            TextButton(
              key: const ValueKey('continuation-login'),
              onPressed: () => account(false),
              child: const Text('¿Ya tienes una cuenta? Inicia sesión',
                textAlign: TextAlign.center),
            ),
            if (showPatron) ...[
              const SizedBox(height: 8),
              Divider(color: colors.outlineVariant),
              const SizedBox(height: 12),
              Container(
                decoration: BoxDecoration(
                  color: colors.primaryContainer.withValues(alpha: 0.48),
                  borderRadius: BorderRadius.circular(18),
                ),
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Icon(Icons.local_cafe_outlined,
                        color: colors.primary, size: 28),
                      const SizedBox(width: 10),
                      Expanded(child: Text('¿Y si nos invitas un café?',
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: colors.onSurface, fontWeight: FontWeight.w700))),
                    ]),
                    const SizedBox(height: 8),
                    const Text('Conviértete en Mecenas, accede a todas las herramientas educativas y ayuda a que el arte llegue a más aulas.'),
                    const SizedBox(height: 6),
                    Text('Tu aporte incluye cupos para guardar análisis cuando se habilite el guardado.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant)),
                    const SizedBox(height: 8),
                    TextButton(
                      key: const ValueKey('continuation-patron'),
                      onPressed: () {
                        if (stillGuest != null && !stillGuest()) {
                          onRetry();
                          return;
                        }
                        // Informational screen only; no payment or grant.
                        context.go(AppRoutes.patrons);
                      },
                      style: TextButton.styleFrom(
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        textStyle: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700)),
                      child: const Text('Conoce cómo ser Mecenas →'),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            _returnButtons(context),
          ],
        ),
      ),
    );
  }

  Widget _returnButtons(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final style = FilledButton.styleFrom(
      backgroundColor: colors.primaryContainer,
      foregroundColor: colors.onPrimaryContainer,
      minimumSize: const Size(0, 48),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    );
    final catalogue = FilledButton.tonalIcon(
      key: const ValueKey('continuation-catalogue'),
      onPressed: onCatalogue,
      style: style,
      icon: const Icon(Icons.grid_view_rounded, size: 18),
      label: const Text('Volver al catálogo', textAlign: TextAlign.center),
    );
    if (onFirst == null) return catalogue;
    final first = FilledButton.tonalIcon(
      key: const ValueKey('continuation-first'),
      onPressed: onFirst,
      style: style,
      icon: const Icon(Icons.arrow_back, size: 18),
      label: const Text('Volver a mi primera obra', textAlign: TextAlign.center),
    );
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth >= 490 &&
          MediaQuery.textScalerOf(context).scale(14) <= 17) {
        return Row(children: [
          Expanded(child: first),
          const SizedBox(width: 10),
          Expanded(child: catalogue),
        ]);
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        first, const SizedBox(height: 8), catalogue,
      ]);
    });
  }
}
