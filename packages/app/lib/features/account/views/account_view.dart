import 'package:art_analyst_app/features/account/views/patron_session_boundary.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_routes.dart';
import '../../../core/router/catalogue_resume.dart';
import '../../../core/access_policy.dart';
import '../../catalog/cubit/catalog_cubit.dart';
import '../data/access_resolver.dart';
import 'account_presentation.dart';
import '../data/account_gateway.dart';
import '../data/teacher_access_gateway.dart';

enum _Mode { login, register, confirm, requestRecovery, recover }

/// The existing account flow, optionally returning to one validated
/// catalogue artwork after a verified adult sign-in or confirmation.
class AccountView extends StatefulWidget {
  final AccountGateway gateway;
  final TeacherAccessGateway? teacherAccess;
  final String? resumeArtworkId;
  final bool registerInitially;
  const AccountView({super.key, required this.gateway, this.teacherAccess,
    this.resumeArtworkId, this.registerInitially = false});

  @override
  State<AccountView> createState() => _AccountViewState();
}

class _AccountViewState extends State<AccountView> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  final _alias = TextEditingController();
  _Mode _mode = _Mode.login;
  StreamSubscription<String?>? _sub;
  AccountProfile? _profile;
  String? _sessionId;
  String? _notice;
  bool _error = false;
  bool _busy = true;
  bool _ready = false;
  bool _pendingSync = false;
  bool _canManageCodes = false;
  int _identityRevision = 0;

  @override
  void initState() {
    super.initState();
    if (widget.registerInitially && widget.resumeArtworkId != null) {
      _mode = _Mode.register;
    }
    _initialize();
  }

  Future<void> _initialize() async {
    if (mounted) setState(() { _busy = true; _notice = null; _error = false; });
    try {
      await widget.gateway.initialize();
      if (!mounted) return;
      _ready = true;
      _sub ??= widget.gateway.sessionChanges.listen((id) {
        if (!mounted) return;
        if (id != _sessionId) {
          _identityRevision++;
          setState(() { _sessionId = id; _profile = null; _canManageCodes = false; _alias.clear(); });
          if (_busy) {
            _pendingSync = true;
          } else {
            _reload();
          }
        }
      }, onError: (Object error, StackTrace stack) {
        if (!mounted) return;
        _identityRevision++;
        setState(() {
          _profile = null; _canManageCodes = false;
          _alias.clear();
          _notice = 'No se pudo verificar la sesión. Comprueba la conexión.';
          _error = true;
        });
      });
      await _syncProfile();
    } catch (_) {
      if (mounted) setState(() {
        _notice = 'No se pudo conectar o verificar el perfil. Puedes volver al catálogo.';
        _error = true;
      });
    } finally {
      _finish();
    }
  }

  void _finish() {
    if (!mounted) return;
    setState(() => _busy = false);
    if (_pendingSync) {
      _pendingSync = false;
      _reload();
    }
  }

  Future<void> _syncProfile() async {
    final id = widget.gateway.userId;
    if (!mounted) return;
    _pendingSync = false;
    setState(() { _sessionId = id; _profile = null; _canManageCodes = false; _alias.clear(); });
    if (id == null) return;
    final profile = await widget.gateway.loadProfile();
    if (!mounted) return;
    if (widget.gateway.userId != id || profile.id != id) {
      _pendingSync = true;
      return;
    }
    setState(() { _profile = profile; _alias.text = profile.alias ?? ''; });
    // Check permission with the same server-authorized RPC used by the panel.
    final access = widget.teacherAccess;
    if (access != null && !access.isAnonymous) {
      bool allowed = false;
      try { allowed = await access.listTeacherCodes() != null; } catch (_) {}
      if (mounted && _sessionId == id && widget.gateway.userId == id && !access.isAnonymous) {
        setState(() => _canManageCodes = allowed);
      }
    }
  }

  Future<void> _reload() async {
    if (_busy || !mounted) return;
    setState(() { _busy = true; _notice = null; _error = false; });
    try {
      await _syncProfile();
    } catch (_) {
      if (mounted) setState(() {
        _profile = null; _canManageCodes = false;
        _notice = 'No se pudo verificar el perfil. Intenta nuevamente.';
        _error = true;
      });
    } finally {
      _finish();
    }
  }

  void _switch(_Mode mode, {String? notice}) {
    if (!mounted) return;
    _password.clear();
    _code.clear();
    setState(() { _mode = mode; _notice = notice; _error = false; });
  }

  void _message(String message, {bool error = false}) {
    if (!mounted) return;
    setState(() { _notice = message; _error = error; });
  }

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    final email = _email.text.trim();
    final password = _password.text;
    final code = _code.text.trim();
    final mode = _mode;
    setState(() { _busy = true; _notice = null; _error = false; });
    try {
      switch (mode) {
        case _Mode.login:
          await widget.gateway.signIn(email, password);
          if (mounted) _switch(_Mode.login);
          break;
        case _Mode.register:
          await widget.gateway.register(email, password);
          if (mounted) {
            _switch(_Mode.confirm,
                notice: 'Si procede, recibirás un código de verificación en Mailpit.');
          }
          break;
        case _Mode.confirm:
          await widget.gateway.confirm(email, code);
          if (mounted) _switch(_Mode.login);
          break;
        case _Mode.requestRecovery:
          // Do not disclose whether an email belongs to an existing account.
          try {
            await widget.gateway.requestRecovery(email);
          } catch (_) {
            // Same outward response for an unknown/limited address. The
            // user can retry and the diagnostic banner reports connectivity.
          }
          if (mounted) _switch(_Mode.recover,
              notice: 'Si la cuenta existe y la solicitud puede enviarse, recibirás un código en Mailpit.');
          break;
        case _Mode.recover:
          await widget.gateway.recover(email, code, password);
          if (mounted) _switch(_Mode.login,
              notice: 'Contraseña actualizada. Inicia sesión nuevamente.');
          break;
      }
      await _syncProfile();
      if (mode == _Mode.login || mode == _Mode.confirm) {
        await _resumeCatalogue();
      }
    } catch (_) {
      _message('No se pudo completar la solicitud. Revisa los datos, el código o la conexión e inténtalo nuevamente.', error: true);
      // A session may actually have changed even if the subsequent read failed.
      if (mounted) {
        setState(() {
          _sessionId = widget.gateway.userId;
          _profile = null; _canManageCodes = false;
          _alias.clear();
        });
      }
    } finally {
      if (mounted) { _password.clear(); _code.clear(); }
      _finish();
    }
  }

  Future<void> _resumeCatalogue() async {
    final target = widget.resumeArtworkId;
    if (target == null || !mounted) return;
    final gateway = widget.gateway;
    final id = gateway.userId;
    if (gateway is! AccessReadGateway || id == null ||
        id != _sessionId || _profile?.id != id) {
      _message('Comprueba tu perfil y verifica tu correo para volver a la obra.',
        error: true);
      return;
    }
    final revision = _identityRevision;
    final snapshot = await AccessResolver(gateway as AccessReadGateway).resolve();
    if (!mounted || revision != _identityRevision ||
        gateway.userId != id || _sessionId != id ||
        ModalRoute.of(context)?.isCurrent == false) return;
    if (snapshot.userId != id ||
        (snapshot.mode != AccessMode.account && snapshot.mode != AccessMode.patron)) {
      _message('No pudimos comprobar tu correo y acceso. Reintenta o cierra sesión para verificar tu correo.',
        error: true);
      return;
    }
    final destination = CatalogueResume.destination(
      context.read<CatalogCubit>().state, target);
    if (destination == null) {
      _message('No encontramos la obra en el catálogo disponible. Puedes volver al catálogo.',
        error: true);
      return;
    }
    // The destination route repeats the catalogue/license/session boundary.
    context.go(destination);
  }

  Future<void> _retryResume() async {
    if (_busy || !mounted) return;
    setState(() { _busy = true; _notice = null; _error = false; });
    try {
      await _syncProfile();
      await _resumeCatalogue();
    } catch (_) {
      _message('No pudimos comprobar el acceso. Reintenta con conexión.',
        error: true);
    } finally {
      _finish();
    }
  }

  Future<void> _saveAlias() async {
    if (_busy || !AccountInput.alias(_alias.text)) {
      if (!_busy) _message('El alias admite hasta 40 caracteres.', error: true);
      return;
    }
    final id = _sessionId;
    if (id == null || id != widget.gateway.userId) return;
    setState(() { _busy = true; _notice = null; _error = false; });
    try {
      final profile = await widget.gateway.saveAlias(_alias.text);
      if (mounted && widget.gateway.userId == id && profile.id == id) {
        setState(() { _profile = profile; _alias.text = profile.alias ?? ''; });
        _message('Alias guardado.');
      }
    } catch (_) {
      _message('No se pudo guardar el alias. Intenta nuevamente.', error: true);
    } finally {
      _finish();
    }
  }

  Future<void> _logout() async {
    if (_busy) return;
    setState(() { _busy = true; _profile = null; _canManageCodes = false; _alias.clear(); });
    try {
      await widget.gateway.signOut();
      if (!mounted) return;
      _email.clear();
      _switch(_Mode.login, notice: 'Sesión cerrada.');
      await _syncProfile();
    } catch (_) {
      if (mounted) setState(() => _sessionId = widget.gateway.userId);
      _message('No se pudo confirmar el cierre de sesión. Reintenta con conexión.', error: true);
    } finally {
      _finish();
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _email.dispose(); _password.dispose(); _code.dispose(); _alias.dispose();
    super.dispose();
  }

  String get _heading => switch (_mode) {
    _Mode.login => 'Iniciar sesión',
    _Mode.register => 'Crear cuenta',
    _Mode.confirm => 'Verificar correo',
    _Mode.requestRecovery => 'Recuperar contraseña',
    _Mode.recover => 'Nueva contraseña',
  };

  Widget _link(String label, _Mode mode) => TextButton(
    onPressed: _busy ? null : () => _switch(mode),
    child: Text(label, textAlign: TextAlign.center),
  );

  InputDecoration _fieldDecoration(String label, IconData icon, {String? helper}) =>
      InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, size: 20),
        helperText: helper,
        helperMaxLines: 3,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      );

  Widget _authForm() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final needsPassword = _mode == _Mode.login || _mode == _Mode.register || _mode == _Mode.recover;
    final needsCode = _mode == _Mode.confirm || _mode == _Mode.recover;
    return Form(
      key: _formKey,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(_heading, style: AccountPresentation.heading(context)),
        const SizedBox(height: 8),
        if (_mode == _Mode.login)
          Text('Solicitamos tu correo para proteger el acceso y prevenir usos indebidos.',
            style: AccountPresentation.supporting(context)),
        if (_mode == _Mode.register) ...[
          Text('Regístrate gratis para analizar las 34 obras del catálogo.',
            key: const ValueKey('account-register-lead'),
            style: AccountPresentation.lead(context)),
          const SizedBox(height: 8),
          Text('Solicitamos tu correo por seguridad y para prevenir usos indebidos.',
            style: AccountPresentation.supporting(context)),
          const SizedBox(height: 12),
          const AccountNote(
            key: ValueKey('account-local-note'),
            icon: Icons.info_outline,
            title: 'Entorno de prueba local',
            message: 'Solo para personas adultas. No introduzcas datos reales de estudiantes.',
          ),
        ],
        if (_mode == _Mode.requestRecovery)
          Text('Ingresa tu correo para solicitar un código de recuperación.',
            style: AccountPresentation.supporting(context)),
        if (needsCode) ...[
          Text('Introduce el código de seis dígitos del correo local (Mailpit).',
            style: AccountPresentation.lead(context)),
          if (widget.resumeArtworkId != null && _mode == _Mode.confirm) ...[
            const SizedBox(height: 8),
            Text('Después de verificar tu correo podrás volver a la obra que elegiste.',
              style: AccountPresentation.supporting(context)),
          ],
        ],
        const SizedBox(height: 16),
        TextFormField(
          key: const ValueKey('account-email'),
          controller: _email, enabled: !_busy,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false, enableSuggestions: false,
          decoration: _fieldDecoration('Correo electrónico', Icons.mail_outline),
          validator: (v) => AccountInput.email(v ?? '') ? null : 'Introduce un correo válido.',
        ),
        if (needsCode) ...[
          const SizedBox(height: 12),
          TextFormField(
            key: const ValueKey('account-code'),
            controller: _code, enabled: !_busy,
            keyboardType: TextInputType.number,
            decoration: _fieldDecoration('Código de verificación', Icons.dialpad),
            validator: (v) => AccountInput.code(v ?? '') ? null : 'Introduce seis dígitos.',
          ),
        ],
        if (needsPassword) ...[
          const SizedBox(height: 12),
          TextFormField(
            key: const ValueKey('account-password'),
            controller: _password, enabled: !_busy, obscureText: true,
            autocorrect: false, enableSuggestions: false,
            decoration: _fieldDecoration(
              _mode == _Mode.recover ? 'Nueva contraseña' : 'Contraseña',
              Icons.lock_outline,
              helper: _mode == _Mode.login ? null : 'Mínimo 10 caracteres; máximo 72 bytes.',
            ),
            validator: (v) {
              final p = v ?? '';
              if (_mode == _Mode.login) return p.isEmpty ? 'Introduce tu contraseña.' : null;
              return AccountInput.newPassword(p) ? null : 'Contraseña demasiado corta o larga.';
            },
          ),
        ],
        const SizedBox(height: 18),
        FilledButton(
          key: const ValueKey('account-submit'),
          onPressed: _busy ? null : _submit,
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 52),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            textStyle: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          child: Text(switch (_mode) {
            _Mode.login => 'Entrar',
            _Mode.register => 'Registrarme',
            _Mode.confirm => 'Confirmar código',
            _Mode.requestRecovery => 'Solicitar código',
            _Mode.recover => 'Cambiar contraseña',
          }),
        ),
        const SizedBox(height: 8),
        if (_mode == _Mode.login) ...[
          OutlinedButton.icon(
            key: const ValueKey('account-register'),
            onPressed: _busy ? null : () => _switch(_Mode.register),
            icon: const Icon(Icons.person_add_outlined, size: 20),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 48),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              side: BorderSide(color: colors.primary, width: 1.4),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              textStyle: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            label: const Text('Crear una cuenta', textAlign: TextAlign.center),
          ),
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 4,
            children: [
              _link('Olvidé mi contraseña', _Mode.requestRecovery),
              _link('Verificar mi correo', _Mode.confirm),
            ],
          ),
        ] else _link('Volver al inicio de sesión', _Mode.login),
      ]),
    );
  }

  Widget _signedIn() {
    if (widget.teacherAccess?.isAnonymous == true) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Sesión estudiantil', style: AccountPresentation.heading(context)),
        const SizedBox(height: 10),
        const Text('Consulta la vigencia, el alias o el cierre de tu sesión desde Acceso estudiante.'),
        FilledButton(onPressed: _busy ? null : () => context.go(AppRoutes.studentAccess),
          child: const Text('Acceso estudiante')),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Text('Mi perfil', style: AccountPresentation.heading(context)),
    const SizedBox(height: 12),
    Text('Con tu correo verificado puedes analizar las 34 obras del catálogo.',
      style: AccountPresentation.lead(context)),
    const SizedBox(height: 8),
    Text('El acceso completo requiere una vigencia de Estudiante o Mecenas.',
      style: AccountPresentation.supporting(context)),
    const SizedBox(height: 6),
    Text('El guardado de análisis todavía no está habilitado.',
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant)),
    if (widget.resumeArtworkId != null) ...[
      const SizedBox(height: 12),
      FilledButton.tonal(
        key: const ValueKey('account-resume'),
        onPressed: _busy ? null : _retryResume,
        child: const Text('Continuar a la obra'),
      ),
    ],
    const SizedBox(height: 16),
    if (_profile != null) ...[
      TextField(
        key: const ValueKey('account-alias'),
        controller: _alias,
        enabled: !_busy,
        maxLength: 40,
        decoration: _fieldDecoration('Alias (opcional)', Icons.person_outline),
      ),
      FilledButton(onPressed: _busy ? null : _saveAlias,
        style: AccountPresentation.primary(context), child: const Text('Guardar alias')),
    ] else
      OutlinedButton(onPressed: _busy ? null : _reload, child: const Text('Comprobar perfil')),
    const SizedBox(height: 12),
    if (_canManageCodes)
      FilledButton(onPressed: _busy ? null : () => context.go(AppRoutes.teacherCodes),
        child: const Text('Administrar códigos docentes')),
    OutlinedButton.icon(onPressed: _busy ? null : _logout,
      style: AccountPresentation.outlined(context),
      icon: const Icon(Icons.logout_rounded, size: 19),
      label: const Text('Cerrar sesión', textAlign: TextAlign.center)),
  ]);
  }

  Widget _studentCard() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      color: colors.secondaryContainer,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Icon(Icons.school_outlined, size: 30, color: colors.onSecondaryContainer),
            ),
            const SizedBox(height: 8),
            Text('¿Tienes un código docente?', style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700, color: colors.onSecondaryContainer,
            )),
            const SizedBox(height: 8),
            Text('Ingresa con el código de tu curso. No necesitas correo.',
              style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSecondaryContainer)),
            const SizedBox(height: 16),
            FilledButton.tonalIcon(
              key: const ValueKey('account-student'),
              onPressed: _busy ? null : () => context.go(AppRoutes.studentAccess),
              icon: const Icon(Icons.school_outlined, size: 20),
              label: const Text('Acceso estudiante', textAlign: TextAlign.center),
              style: FilledButton.styleFrom(
                backgroundColor: colors.surface,
                foregroundColor: colors.onSurface,
                minimumSize: const Size(0, 48),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                textStyle: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _accountCard() {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_busy) const LinearProgressIndicator(),
          if (_notice != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 14, top: 8),
              child: Semantics(
                liveRegion: true,
                child: Text(_notice!, style: TextStyle(color: _error ? colors.error : null)),
              ),
            ),
          if (!_ready)
            TextButton(onPressed: _busy ? null : _initialize, child: const Text('Comprobar conexión'))
          else if (_sessionId != null)
            _signedIn()
          else
            _authForm(),
          const Divider(height: 24),
          FilledButton.tonalIcon(
            key: const ValueKey('account-return-catalog'),
            onPressed: () => context.go(AppRoutes.catalog),
            style: AccountPresentation.tonal(context),
            icon: const Icon(Icons.grid_view_rounded, size: 18),
            label: const Text('Continuar al catálogo', textAlign: TextAlign.center),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AccountBackBar(
      actions: const [PatronHeaderAction(), SizedBox(width: 8)],
      tooltip: 'Volver al catálogo',
      onBack: () => context.go(AppRoutes.catalog),
    ),
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          key: const ValueKey('account-scroll'),
          padding: const EdgeInsets.all(16),
          child: LayoutBuilder(builder: (context, constraints) {
            final showStudent = _ready && _sessionId == null && widget.teacherAccess != null;
            final wide = showStudent && constraints.maxWidth >= 760 &&
                MediaQuery.textScalerOf(context).scale(16) <= 20;
            return ConstrainedBox(
              constraints: BoxConstraints(maxWidth: wide ? 860 : 510),
              child: wide
                  ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(flex: 3, child: _accountCard()),
                      const SizedBox(width: 16),
                      Expanded(flex: 2, child: _studentCard()),
                    ])
                  : Column(mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      _accountCard(),
                      if (showStudent) ...[
                        const SizedBox(height: 14),
                        _studentCard(),
                      ],
                    ]),
            );
          }),
        ),
      ),
    ),
  );
}
