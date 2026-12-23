import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_routes.dart';
import '../data/patron_gateway.dart';
import '../data/teacher_access_gateway.dart';
import 'patron_session_boundary.dart';
import 'account_presentation.dart';

class PatronView extends StatelessWidget {
  final PatronGateway gateway;
  const PatronView({super.key, required this.gateway});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AccountBackBar(
      tooltip: 'Volver al catálogo',
      onBack: () => context.go(AppRoutes.catalog),
    ),
    body: PatronSessionBoundary(
      gateway: gateway,
      builder: (context, session, retry) => SafeArea(
        child: Center(
          child: SingleChildScrollView(
            key: const ValueKey('patron-scroll'),
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 960),
              child: session.audience == null
                  ? _neutral(context, session.failed
                      ? 'No se pudo verificar la sesión.'
                      : 'Comprobando la sesión…',
                      retry: session.failed ? retry : null)
                  : session.audience == PatronAudience.student
                      ? _neutral(context, 'Tu acceso estudiantil es gratuito.',
                          student: true)
                      : _PatronContent(
                          key: ValueKey(session.revision),
                          gateway: gateway,
                          userId: session.userId,
                        ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _neutral(BuildContext context, String message, {
    VoidCallback? retry, bool student = false,
  }) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(message, key: const ValueKey('patron-neutral'),
          style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        if (retry != null)
          OutlinedButton(onPressed: retry, child: const Text('Comprobar sesión')),
        if (student)
          OutlinedButton(
            onPressed: () => context.go(AppRoutes.studentAccess),
            child: const Text('Acceso estudiante'),
          ),
        const SizedBox(height: 12),
        const _ReturnToCatalog(),
      ]),
    ),
  );
}

/// A visible return action without competing with the contribution options.
class _ReturnToCatalog extends StatelessWidget {
  const _ReturnToCatalog();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.center,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.tonalIcon(
            key: const ValueKey('patron-return-catalog'),
            onPressed: () => context.go(AppRoutes.catalog),
            icon: const Icon(Icons.arrow_back_rounded),
            label: const Text('Continuar al catálogo',
              textAlign: TextAlign.center),
            style: AccountPresentation.tonal(context),
          ),
        ),
      ),
    );
  }
}

/// This subtree is replaced on every identity verification. No amount or
/// personal data survives a change of session.
class _PatronContent extends StatefulWidget {
  final PatronGateway gateway;
  final String? userId;
  const _PatronContent({super.key, required this.gateway, required this.userId});

  @override
  State<_PatronContent> createState() => _PatronContentState();
}

class _PatronContentState extends State<_PatronContent> {
  PatronStatus? _status;
  bool _loading = false;
  bool _failed = false;
  bool _updated = false;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    if (widget.userId != null) _load();
  }

  bool get _sameSession => widget.gateway.userId == widget.userId &&
      !widget.gateway.isAnonymous;

  Future<void> _load({bool manual = false}) async {
    if (_loading || widget.userId == null || !_sameSession) return;
    final revision = ++_revision;
    setState(() {
      _loading = true;
      _failed = false;
      _updated = false;
      _status = null;
    });
    try {
      final status = await widget.gateway.loadPatronStatus();
      if (!mounted || revision != _revision) return;
      if (!_sameSession || status.userId != widget.userId) {
        throw StateError('Session changed');
      }
      setState(() {
        _status = status;
        _updated = manual;
      });
    } catch (_) {
      if (mounted && revision == _revision) setState(() => _failed = true);
    } finally {
      if (mounted && revision == _revision) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _revision++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // Do not expose a quote based on another identity or a failed refresh.
    final verified = _sameSession ? _status : null;
    final guest = widget.userId == null && _sameSession;
    final status = guest
        ? _guest(context)
        : _PatronAccountPanel(status: verified, loading: _loading, failed: _failed,
            updated: verified != null && _updated,
            onRefresh: _loading || !_sameSession ? null : () => _load(manual: true));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: colors.primary,
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: colors.onPrimary.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(Icons.local_cafe_outlined, size: 26, color: colors.onPrimary),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text('Invítame un café',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: colors.onPrimary, fontWeight: FontWeight.w700,
                    ))),
                ],
              ),
              const SizedBox(height: 16),
              Text('Que el arte llegue a más aulas.',
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: colors.onPrimary,
                  fontWeight: FontWeight.w800,
                  height: 1.15,
                )),
              const SizedBox(height: 12),
              Text(
                'Tu colaboración ayuda a sostener ANALIZA y el acceso gratuito para estudiantes.',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: colors.onPrimary, height: 1.45,
                ),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 16),
        LayoutBuilder(builder: (context, constraints) {
          final wide = constraints.maxWidth >= 820 &&
              MediaQuery.textScalerOf(context).scale(16) <= 20;
          // A non-null expiry is active according to the last server check.
          // Do not infer eligibility from a device clock. Refresh to recheck.
          final calculator = guest || verified != null
              ? _ContributionCalculator(
                  key: ValueKey(verified?.activeUntil != null ? 'voluntary' : 'activation'),
                  voluntary: verified?.activeUntil != null,
                  guest: guest,
                )
              : Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(_loading
                      ? 'Comprobando si tienes una vigencia activa…'
                      : 'Actualiza tu estado para saber si tu aporte activa beneficios o es voluntario.',
                      key: const ValueKey('patron-quote-withheld')),
                  ),
                );
          return wide
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 6, child: calculator),
                  const SizedBox(width: 16),
                  Expanded(flex: 5, child: status),
                ])
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  calculator,
                  const SizedBox(height: 16),
                  status,
                ]);
        }),
        const SizedBox(height: 20),
        const _ReturnToCatalog(),
      ],
    );
  }

  Widget _guest(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Tu cuenta', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        const Text('Si ya tienes una cuenta, inicia sesión para consultar tu vigencia y cupos.'),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          onPressed: () => context.go(AppRoutes.account),
          icon: const Icon(Icons.person_outline),
          label: const Text('Ir a Cuenta'),
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
        ),
      ]),
    ),
  );
}

class _ContributionCalculator extends StatefulWidget {
  final bool voluntary;
  final bool guest;
  const _ContributionCalculator({super.key, required this.voluntary, required this.guest});

  @override
  State<_ContributionCalculator> createState() => _ContributionCalculatorState();
}

class _ContributionCalculatorState extends State<_ContributionCalculator> {
  final _amount = TextEditingController(text: '3000');
  String _customAmount = '10000';
  int _selection = 0;
  bool get _custom => _selection == 2;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _select(int index) {
    if (index == _selection) return;
    setState(() {
      if (_custom) _customAmount = _amount.text;
      _selection = index;
      _amount.text = index == 2 ? _customAmount : (index == 0 ? '3000' : '6000');
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quote = PatronQuote.parse(_amount.text, voluntary: widget.voluntary);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.voluntary ? '¡Gracias por seguir apoyando el arte!' : 'Elige tu aporte',
            key: const ValueKey('patron-contribution-heading'),
            style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          if (widget.voluntary) ...[
            const SizedBox(height: 8),
            Text('Ya tienes una vigencia activa. Tu nueva colaboración es voluntaria y no amplía los días de acceso ni los cupos.',
              key: const ValueKey('patron-voluntary-notice'),
              style: theme.textTheme.bodyMedium),
            const SizedBox(height: 8),
            const Text('Los agradecimientos y menciones serán opcionales, con tu autorización.'),
          ] else if (widget.guest) ...[
            const SizedBox(height: 8),
            const Text('Si no tienes una vigencia activa, tu aporte activa 30 días de acceso. Comprueba tu cuenta antes de colaborar.'),
          ],
          const SizedBox(height: 6),
          Text('Un café equivale a \$3.000 CLP. Sin renovación automática.',
            style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 16),
          LayoutBuilder(builder: (context, constraints) {
            final paired = constraints.maxWidth >= 270 &&
                MediaQuery.textScalerOf(context).scale(14) <= 17;
            final one = _amountOption(context, 0, 'patron-one', '1 café', r'$3.000');
            final two = _amountOption(context, 1, 'patron-two', '2 cafés', r'$6.000');
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (paired)
                IntrinsicHeight(child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: one),
                    const SizedBox(width: 10),
                    Expanded(child: two),
                  ],
                ))
              else ...[
                one,
                const SizedBox(height: 10),
                two,
              ],
              const SizedBox(height: 10),
              Semantics(
                selected: _custom,
                child: OutlinedButton.icon(
                  key: const ValueKey('patron-custom'),
                  onPressed: () => _select(2),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.all(12),
                    backgroundColor: _custom ? scheme.primaryContainer : scheme.surface,
                    foregroundColor: _custom ? scheme.onPrimaryContainer : scheme.onSurface,
                    side: BorderSide(color: _custom ? scheme.primary : scheme.outlineVariant,
                      width: _custom ? 2 : 1),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    textStyle: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  icon: Icon(_custom ? Icons.check_circle : Icons.edit_outlined, size: 20),
                  label: const Text('Elegir otro monto', textAlign: TextAlign.center),
                ),
              ),
              const SizedBox(height: 8),
              Text(r'Monto sugerido: $10.000 CLP',
                key: const ValueKey('patron-suggested-amount'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600, color: scheme.onSurface)),
              const SizedBox(height: 4),
              Text(r'Tú decides cuánto aportar, desde $3.000 CLP.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant)),
            ]);
          }),
          if (_custom) ...[
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('patron-amount'),
              controller: _amount,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(10)],
              decoration: InputDecoration(
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                labelText: 'Monto de tu aporte (CLP)',
                errorMaxLines: 2,
                errorText: quote == null ? 'Introduce un monto válido.' : null,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
          const SizedBox(height: 16),
          if (quote != null)
            Semantics(
              liveRegion: true,
              child: Container(
                key: const ValueKey('patron-quote'),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: DefaultTextStyle.merge(
                  style: TextStyle(color: scheme.onSecondaryContainer),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(widget.voluntary ? 'Aporte voluntario' : 'Con este aporte', style: theme.textTheme.labelLarge?.copyWith(
                      color: scheme.onSecondaryContainer,
                    )),
                    const SizedBox(height: 4),
                    Text('${PatronQuote.formatClp(quote.amountClp)} CLP',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: scheme.onSecondaryContainer, fontWeight: FontWeight.w700,
                      )),
                    const SizedBox(height: 10),
                    if (quote.voluntary) ...[
                      _benefit(context, Icons.favorite_border,
                        'Sin días ni cupos adicionales'),
                      const SizedBox(height: 10),
                      const Text('Tu colaboración sostiene el acceso gratuito estudiantil.'),
                    ] else ...[
                      _benefit(context, Icons.calendar_month_outlined,
                        '${quote.days} días de acceso'),
                      const SizedBox(height: 8),
                      _benefit(context, Icons.bookmarks_outlined,
                        '${quote.slots} análisis adicionales para guardar'),
                      const SizedBox(height: 10),
                      const Text('Los cupos de cada activación se acumulan. Los días no se acumulan.'),
                    ],
                    const SizedBox(height: 8),
                    const Text('Estimación informativa; la vigencia se confirma al registrar el aporte.'),
                  ]),
                ),
              ),
            ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, size: 18, color: scheme.onSurfaceVariant),
              const SizedBox(width: 8),
              Expanded(child: Text(
                'Calculadora informativa. Los aportes y el guardado de trabajos '
                'aún no están habilitados en este entorno.',
                key: const ValueKey('patron-no-payment'),
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              )),
            ],
          ),
        ]),
      ),
    );
  }

  Widget _amountOption(BuildContext context, int index, String key,
      String label, String price) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final selected = _selection == index;
    final foreground = selected ? scheme.onPrimaryContainer : scheme.onSurface;
    return Semantics(
      selected: selected,
      child: OutlinedButton(
        key: ValueKey(key),
        onPressed: () => _select(index),
        style: OutlinedButton.styleFrom(
          alignment: Alignment.centerLeft,
          minimumSize: const Size(0, 88),
          padding: const EdgeInsets.all(12),
          backgroundColor: selected ? scheme.primaryContainer : scheme.surface,
          foregroundColor: foreground,
          side: BorderSide(color: selected ? scheme.primary : scheme.outlineVariant,
            width: selected ? 2 : 1),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.local_cafe_outlined, size: 21, color: foreground),
              const Spacer(),
              Icon(selected ? Icons.check_circle : Icons.radio_button_unchecked,
                size: 19, color: selected ? scheme.primary : scheme.outline),
            ]),
            const SizedBox(height: 8),
            Text(label, style: theme.textTheme.labelLarge?.copyWith(color: foreground)),
            const SizedBox(height: 2),
            Text(price, style: theme.textTheme.titleLarge?.copyWith(
              color: foreground, fontWeight: FontWeight.w800,
            )),
          ],
        ),
      ),
    );
  }

  Widget _benefit(BuildContext context, IconData icon, String text) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, color: Theme.of(context).colorScheme.onSecondaryContainer),
      const SizedBox(width: 10),
      Expanded(child: Text(text, style: TextStyle(
        fontWeight: FontWeight.w600,
        color: Theme.of(context).colorScheme.onSecondaryContainer,
      ))),
    ],
  );
}

class _PatronAccountPanel extends StatelessWidget {
  final PatronStatus? status;
  final bool loading;
  final bool failed;
  final bool updated;
  final VoidCallback? onRefresh;
  const _PatronAccountPanel({required this.status, required this.loading,
    required this.failed, required this.updated, required this.onRefresh});

  Widget _metric(BuildContext context, String label, int value, {Key? key}) {
    final theme = Theme.of(context);
    return Text.rich(
      TextSpan(
        text: '$label: ',
        children: [
          TextSpan(text: '$value', style: TextStyle(
            color: theme.colorScheme.onSurface, fontWeight: FontWeight.w700,
          )),
        ],
      ),
      key: key,
      style: AccountPresentation.supporting(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = this.status;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final active = status?.activeUntil;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Mi acceso', style: AccountPresentation.heading(context)),
          const SizedBox(height: 14),
          if (loading) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: 12),
            const Text('Consultando vigencia y cupos…'),
          ] else if (status == null)
            AccountNote(
              key: const ValueKey('patron-status-error'),
              icon: Icons.info_outline,
              message: failed ? 'No se pudo verificar tu acceso. Intenta nuevamente.'
                  : 'Acceso sin comprobar.',
            )
          else ...[
            DecoratedBox(
              decoration: BoxDecoration(
                color: active != null ? colors.primaryContainer : colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.outlineVariant),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(active != null ? Icons.check_circle_outline : Icons.schedule_outlined,
                      size: 22, color: colors.primary),
                    const SizedBox(width: 10),
                    Expanded(child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(active != null
                            ? 'Acceso vigente según la última consulta'
                            : 'Sin vigencia activa',
                          key: ValueKey(active != null ? 'patron-active' : 'patron-inactive'),
                          style: AccountPresentation.section(context)),
                        if (active != null) ...[
                          const SizedBox(height: 4),
                          Text('Hasta: ${AccessInput.dateTimeLabel(active)} (hora local)',
                            style: AccountPresentation.supporting(context)),
                        ] else if (status.quota > 0) ...[
                          const SizedBox(height: 4),
                          Text('Conservas los cupos asignados.',
                            style: AccountPresentation.supporting(context)),
                        ],
                      ],
                    )),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text('Cupos de análisis', style: AccountPresentation.section(context)),
            const SizedBox(height: 8),
            _metric(context, 'Cupos asignados', status.quota,
              key: const ValueKey('patron-quota')),
            const SizedBox(height: 6),
            _metric(context, 'Análisis guardados', status.savedCount),
            const SizedBox(height: 6),
            _metric(context, 'Cupos sin utilizar', status.remaining),
            if (status.quota > 0) ...[
              const SizedBox(height: 10),
              LinearProgressIndicator(
                value: (status.savedCount / status.quota).clamp(0.0, 1.0).toDouble(),
                semanticsLabel: 'Proporción de cupos utilizados',
              ),
            ],
          ],
          const SizedBox(height: 14),
          OutlinedButton.icon(
            key: const ValueKey('patron-refresh-status'),
            onPressed: onRefresh,
            icon: const Icon(Icons.refresh),
            label: const Text('Actualizar estado', textAlign: TextAlign.center),
            style: AccountPresentation.outlined(context),
          ),
          if (updated && !loading && status != null) ...[
            const SizedBox(height: 8),
            Semantics(
              liveRegion: true,
              child: Text('Estado actualizado.',
                key: const ValueKey('patron-refresh-success'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.primary, fontWeight: FontWeight.w600,
                )),
            ),
          ],
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => context.go(AppRoutes.account),
            child: const Text('Ir a Cuenta'),
          ),
        ]),
      ),
    );
  }
}
