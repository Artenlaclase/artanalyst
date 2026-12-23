import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_routes.dart';
import '../data/teacher_access_gateway.dart';
import '../data/teacher_code_download.dart';
import 'account_presentation.dart';

/// F2.3-B local UI. Server grants are never inferred from role or a code string.
class TeacherAccessView extends StatefulWidget {
  final TeacherAccessGateway gateway;
  final bool ownerMode;
  const TeacherAccessView({super.key, required this.gateway, this.ownerMode = false});

  @override
  State<TeacherAccessView> createState() => _TeacherAccessViewState();
}

class _TeacherAccessViewState extends State<TeacherAccessView> {
  final _code = TextEditingController();
  final _alias = TextEditingController();
  final _course = TextEditingController();
  final _seats = TextEditingController();
  final _start = TextEditingController();
  final _end = TextEditingController();
  StreamSubscription<String?>? _subscription;
  String? _sessionId;
  StudentAccess? _student;
  List<TeacherCode>? _codes;
  String? _issued; // In memory, only until dismissed/navigation/session change.
  String? _revealedId;
  String? _revealed;
  int _sessionGeneration = 0;
  String? _notice;
  bool _error = false;
  bool _busy = true;
  bool _ready = false;
  bool _pendingRefresh = false;
  bool _creatorOpen = false;

  TeacherAccessGateway get _gateway => widget.gateway;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  void _clearRevealed() {
    _revealed = null;
    _revealedId = null;
  }

  void _forgetSessionData() {
    _sessionGeneration++;
    _creatorOpen = false;
    _clearRevealed();
    _student = null;
    _codes = null;
    _issued = null;
    _alias.clear();
    _code.clear();
    _course.clear();
    _seats.clear();
    _start.clear();
    _end.clear();
  }

  void _message(String text, {bool error = false}) {
    if (mounted) setState(() { _notice = text; _error = error; });
  }

  void _finish() {
    if (!mounted) return;
    setState(() => _busy = false);
    if (_pendingRefresh) {
      _pendingRefresh = false;
      _reload(keepNotice: true);
    }
  }

  Future<void> _initialize() async {
    if (!mounted) return;
    setState(() { _busy = true; _notice = null; _error = false; });
    try {
      await _gateway.initialize();
      if (!mounted) return;
      _ready = true;
      _sessionId = _gateway.userId;
      _subscription ??= _gateway.sessionChanges.listen((id) {
        if (!mounted || id == _sessionId) return;
        setState(() {
          _sessionId = id;
          _forgetSessionData();
        });
        if (_busy) {
          _pendingRefresh = true;
        } else {
          _reload();
        }
      }, onError: (Object _, StackTrace __) {
        if (!mounted) return;
        setState(() {
          _forgetSessionData();
          _notice = 'No se pudo verificar la sesión.';
          _error = true;
        });
      });
      await _refreshData();
    } catch (_) {
      _message('No se pudo verificar el acceso. Comprueba la conexión.', error: true);
    } finally {
      _finish();
    }
  }

  Future<void> _refreshData() async {
    if (!mounted) return;
    final id = _gateway.userId;
    setState(() {
      if (id != _sessionId) {
        _sessionId = id;
        _forgetSessionData();
      }
      _clearRevealed();
      _student = null;
      _codes = null;
      _alias.clear();
    });
    _pendingRefresh = false;
    if (id == null) return;
    if (widget.ownerMode) {
      if (_gateway.isAnonymous) return;
      final codes = await _gateway.listTeacherCodes();
      if (!mounted || _gateway.userId != id || _sessionId != id || _gateway.isAnonymous) return;
      setState(() {
        _codes = codes;
        if (codes == null) { _issued = null; _creatorOpen = false; }
      });
    } else {
      if (!_gateway.isAnonymous) return;
      final snapshot = await _gateway.loadStudentAccess();
      if (!mounted || _gateway.userId != id || _sessionId != id ||
          !_gateway.isAnonymous || snapshot.userId != id) return;
      setState(() {
        _student = snapshot;
        _alias.text = snapshot.alias ?? '';
      });
    }
  }

  Future<void> _reload({bool keepNotice = false}) async {
    if (!mounted || _busy) return;
    setState(() {
      _busy = true;
      if (!keepNotice) { _notice = null; _error = false; _issued = null; }
    });
    try {
      await _refreshData();
    } catch (_) {
      _message('No se pudo comprobar el estado. Intenta nuevamente.', error: true);
    } finally {
      _finish();
    }
  }

  Future<void> _redeem() async {
    if (_busy || !_ready || (_gateway.userId != null && !_gateway.isAnonymous)) return;
    final code = AccessInput.normalizeCode(_code.text);
    if (code == null) {
      _message('Introduce un código docente de 20 caracteres hexadecimales.', error: true);
      return;
    }
    setState(() { _busy = true; _notice = null; _error = false; _student = null; });
    try {
      final accepted = await _gateway.redeemCode(code);
      if (!mounted) return;
      await _refreshData();
      if (accepted && _student?.activeUntil != null) {
        _message('Código canjeado. Acceso estudiantil verificado.');
      } else {
        _message('No se pudo verificar un acceso válido con ese código. Revisa el código o consulta al titular.', error: true);
      }
    } catch (_) {
      _message('No se pudo confirmar el canje. Comprueba la conexión y vuelve a consultar el estado antes de reintentar.', error: true);
    } finally {
      if (mounted) _code.clear();
      _finish();
    }
  }

  Future<void> _saveAlias() async {
    if (_busy || _student?.activeUntil == null || _sessionId != _gateway.userId) return;
    final alias = _alias.text.trim();
    if (alias.runes.length > 40) {
      _message('El alias admite hasta 40 caracteres.', error: true);
      return;
    }
    final id = _gateway.userId;
    setState(() { _busy = true; _notice = null; _error = false; });
    try {
      final snapshot = await _gateway.saveStudentAlias(alias);
      if (mounted && _gateway.userId == id && _sessionId == id && snapshot.userId == id) {
        setState(() { _student = snapshot; _alias.text = snapshot.alias ?? ''; });
        _message('Alias guardado.');
      }
    } catch (_) {
      if (mounted) setState(() { _student = null; _alias.clear(); });
      _message('No se pudo confirmar el guardado. Comprueba el estado.', error: true);
    } finally {
      _finish();
    }
  }

  Future<void> _logout() async {
    if (_busy || !_gateway.isAnonymous) return;
    final id = _gateway.userId;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.logout_rounded, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(child: Text('¿Cerrar sesión estudiantil?',
            style: AccountPresentation.heading(context))),
        ]),
        content: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Al cerrar sesión o borrar los datos del navegador, no podrás recuperar tu sesión estudiantil.',
            style: AccountPresentation.supporting(context)),
          const SizedBox(height: 12),
          const AccountNote(
            icon: Icons.info_outline,
            message: 'Un nuevo acceso puede consumir otro cupo.',
          ),
        ]),
        actions: [
          FilledButton.tonal(
            onPressed: () => Navigator.pop(context, false),
            style: AccountPresentation.tonal(context),
            child: const Text('Conservar sesión', textAlign: TextAlign.center)),
          OutlinedButton(
            onPressed: () => Navigator.pop(context, true),
            style: AccountPresentation.outlined(context),
            child: const Text('Cerrar sesión', textAlign: TextAlign.center)),
        ],
      ),
    );
    if (!mounted || confirmed != true || _busy || id != _gateway.userId || !_gateway.isAnonymous) return;
    setState(() { _busy = true; _forgetSessionData(); });
    try {
      await _gateway.signOut();
      await _refreshData();
      _message('Sesión cerrada.');
    } catch (_) {
      _message('No se pudo confirmar el cierre de sesión. Comprueba la conexión.', error: true);
    } finally {
      _finish();
    }
  }

  Future<void> _issue() async {
    if (_busy || _codes == null || _sessionId != _gateway.userId || _issued != null) return;
    final draft = TeacherCodeDraft.parse(_course.text, _seats.text, _start.text, _end.text);
    if (draft == null) {
      _message('Completa el curso, un cupo entero positivo y fechas válidas (AAAA-MM-DD).', error: true);
      return;
    }
    final id = _gateway.userId;
    setState(() { _clearRevealed(); _busy = true; _notice = null; _error = false; });
    try {
      final issued = await _gateway.issueTeacherCode(draft);
      if (!mounted || _gateway.userId != id || _sessionId != id || _gateway.isAnonymous) return;
      setState(() {
        _issued = issued;
        _creatorOpen = false;
        _course.clear(); _seats.clear(); _start.clear(); _end.clear();
      });
      _message('Código generado. Puedes volver a consultarlo desde el listado.');
      await _refreshData();
    } catch (_) {
      // An RPC may commit before a network failure. Never blindly reissue.
      if (mounted) setState(() => _codes = null);
      _message(_issued == null
          ? 'No se pudo confirmar la emisión. Actualiza el listado antes de intentar crear otro código.'
          : 'Código generado. No se pudo actualizar el listado; copia el código y vuelve a consultar.',
          error: true);
    } finally {
      _finish();
    }
  }

  Future<void> _copyIssued() async {
    final code = _issued;
    if (_busy || code == null || _gateway.userId != _sessionId || _gateway.isAnonymous) return;
    try {
      await Clipboard.setData(ClipboardData(text: code));
      if (_issued == code) _message('Código copiado. Compártelo únicamente con el curso.');
    } catch (_) {
      _message('No se pudo copiar. Selecciona el texto del código.', error: true);
    }
  }

  Future<void> _reveal(TeacherCode code) async {
    if (_busy || _issued != null || _codes == null || !code.canReveal || code.revokedAt != null) return;
    final id = _gateway.userId;
    final generation = _sessionGeneration;
    if (id == null || id != _sessionId || _gateway.isAnonymous) return;
    setState(() { _clearRevealed(); _busy = true; _notice = null; _error = false; });
    try {
      final secret = await _gateway.revealTeacherCode(code.id);
      if (!mounted || generation != _sessionGeneration || id != _gateway.userId ||
          id != _sessionId || _gateway.isAnonymous || _codes == null) return;
      if (secret == null || AccessInput.normalizeCode(secret) != secret) {
        _message('No se pudo consultar el código vigente. Actualiza el listado.', error: true);
        return;
      }
      setState(() { _revealedId = code.id; _revealed = secret; });
    } catch (_) {
      if (mounted && generation == _sessionGeneration) {
        _message('No se pudo verificar el código. Intenta nuevamente.', error: true);
      }
    } finally {
      _finish();
    }
  }

  Future<void> _copyRevealed(String codeId) async {
    final secret = _revealed;
    if (_busy || secret == null || _revealedId != codeId ||
        _sessionId == null || _sessionId != _gateway.userId || _gateway.isAnonymous) return;
    try {
      await Clipboard.setData(ClipboardData(text: secret));
      if (_revealed == secret) _message('Código copiado. Compártelo únicamente con el curso.');
    } catch (_) {
      if (_revealed == secret) _message('No se pudo copiar. Selecciona el código.', error: true);
    }
  }

  void _download(String? secret) {
    if (_busy || secret == null || _sessionId == null ||
        _sessionId != _gateway.userId || _gateway.isAnonymous ||
        (secret != _issued && secret != _revealed)) return;
    try {
      downloadTeacherCode('ANALIZA - Código docente\n$secret\nComparte solo con el curso.\n');
      _message('Descarga solicitada. Conserva el archivo de forma privada.');
    } catch (_) {
      _message('No se pudo descargar el código.', error: true);
    }
  }

  Future<void> _hideIssued() async {
    final code = _issued;
    final id = _gateway.userId;
    if (_busy || code == null || id == null || id != _sessionId || _gateway.isAnonymous) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Ocultar el código en esta pantalla?'),
        content: const Text('El código quedará oculto. Puedes volver a mostrarlo desde el listado mientras esté vigente.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Conservar código')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Ocultar ahora')),
        ],
      ),
    );
    if (!mounted || confirmed != true || _busy ||
        id != _sessionId || id != _gateway.userId || _gateway.isAnonymous || _issued != code) return;
    setState(() { _issued = null; _notice = null; _error = false; });
  }

  Future<void> _rotate(TeacherCode code) async {
    if (_busy || _codes == null || _issued != null || code.revokedAt != null) return;
    setState(_clearRevealed);
    final id = _gateway.userId;
    if (id == null || id != _sessionId || _gateway.isAnonymous) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Regenerar código docente?'),
        content: Text('El código anterior del curso «${code.course}» dejará de admitir canjes. Se conservan las fechas, los cupos utilizados y los permisos ya concedidos. Guarda el nuevo código para compartirlo solo con el curso.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Regenerar')),
        ],
      ),
    );
    if (!mounted || confirmed != true || _busy || _issued != null ||
        id != _sessionId || id != _gateway.userId || _gateway.isAnonymous || _codes == null) return;
    setState(() { _busy = true; _notice = null; _error = false; });
    try {
      final issued = await _gateway.rotateTeacherCode(code.id);
      if (!mounted || _gateway.userId != id || _sessionId != id || _gateway.isAnonymous) return;
      if (issued == null) {
        await _refreshData();
        _message('No se pudo regenerar un código vigente o programado. Consulta el listado.', error: true);
        return;
      }
      setState(() => _issued = issued);
      _message('Código regenerado. El anterior ya no sirve. Puedes volver a consultar el nuevo desde el listado.');
      await _refreshData();
    } catch (_) {
      if (!mounted || _gateway.userId != id || _sessionId != id || _gateway.isAnonymous) return;
      setState(() => _codes = null);
      _message(_issued == null
          ? 'No se pudo confirmar la regeneración. Actualiza el listado antes de volver a intentarlo.'
          : 'Código regenerado. No se pudo actualizar el listado; guarda el código y vuelve a consultar.',
          error: true);
    } finally {
      _finish();
    }
  }

  Future<void> _revoke(TeacherCode code) async {
    if (_busy || _codes == null || _issued != null || code.revokedAt != null) return;
    setState(_clearRevealed);
    final id = _gateway.userId;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Revocar código?'),
        content: Text('El curso «${code.course}» perderá los permisos asociados a este código. Los demás permisos no se modifican.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Revocar')),
        ],
      ),
    );
    if (!mounted || confirmed != true || _busy || id != _sessionId || id != _gateway.userId) return;
    setState(() { _busy = true; _notice = null; _error = false; _issued = null; });
    try {
      final accepted = await _gateway.revokeTeacherCode(code.id);
      await _refreshData();
      _message(accepted ? 'Código revocado.' : 'No se pudo confirmar la revocación.', error: !accepted);
    } catch (_) {
      if (mounted) setState(() => _codes = null);
      _message('No se pudo confirmar la revocación. Consulta el listado.', error: true);
    } finally {
      _finish();
    }
  }

  Future<void> _archive(TeacherCode code) async {
    if (!widget.ownerMode || _busy || _issued != null || _codes == null ||
        !_codes!.any((c) => c.id == code.id)) return;
    final id = _gateway.userId;
    final generation = _sessionGeneration;
    if (id == null || id != _sessionId || _gateway.isAnonymous) return;
    bool sameSession() => mounted && generation == _sessionGeneration &&
        id == _sessionId && id == _gateway.userId && !_gateway.isAnonymous;
    setState(_clearRevealed);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        return AlertDialog(
          scrollable: true,
          title: const Text('¿Eliminar código docente?'),
          content: Text('El código del curso «${code.course}» se retirará del listado y dejará de admitir canjes. '
              'Los permisos asociados quedarán revocados; los demás accesos no cambiarán. '
              'El historial de canjes se conservará. Esta acción no se puede deshacer desde la app.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Eliminar'),
            ),
          ],
        );
      },
    );
    if (!sameSession() || confirmed != true || _busy || _issued != null ||
        _codes == null || !_codes!.any((c) => c.id == code.id)) return;
    setState(() { _busy = true; _notice = null; _error = false; });
    var accepted = false;
    try {
      accepted = await _gateway.archiveTeacherCode(code.id);
      if (!sameSession()) return;
      await _refreshData();
      if (!sameSession()) return;
      final verified = _codes != null && !_codes!.any((c) => c.id == code.id);
      if (accepted && verified) {
        _message('Código eliminado del listado. Historial conservado.');
      } else {
        _message('No se pudo confirmar la eliminación. Actualiza el listado.', error: true);
      }
    } catch (_) {
      if (!sameSession()) return;
      setState(() => _codes = null);
      _message(accepted
          ? 'Código eliminado. No se pudo actualizar el listado; vuelve a consultar.'
          : 'No se pudo confirmar la eliminación. Actualiza el listado antes de volver a intentarlo.',
          error: true);
    } finally {
      _finish();
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _code.dispose(); _alias.dispose(); _course.dispose(); _seats.dispose(); _start.dispose(); _end.dispose();
    _issued = null;
    _clearRevealed();
    super.dispose();
  }

  Widget _field(TextEditingController controller, String label, String key, {
    TextInputType? keyboard, int? maxLength, bool secret = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      key: ValueKey(key), controller: controller, enabled: !_busy,
      keyboardType: keyboard, maxLength: maxLength,
      obscureText: secret, autocorrect: false, enableSuggestions: false,
      decoration: InputDecoration(labelText: label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
    ),
  );

  Widget _studentContent() {
    if (_sessionId != null && !_gateway.isAnonymous) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Acceso estudiantil', style: AccountPresentation.heading(context)),
        const SizedBox(height: 12),
        const Text('Tienes una sesión de cuenta adulta. Para usar un código estudiantil, cierra primero esa sesión desde Cuenta.'),
        TextButton(onPressed: _busy ? null : () => context.go(AppRoutes.account), child: const Text('Ir a Cuenta')),
      ]);
    }
    final until = _student?.activeUntil;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Acceso estudiantil', style: AccountPresentation.heading(context)),
      const SizedBox(height: 6),
      Text('Acceso gratuito con código docente.',
        style: AccountPresentation.supporting(context)),
      const SizedBox(height: 12),
      if (until != null) ...[
        AccountNote(
          key: const ValueKey('student-active'),
          highlighted: true,
          icon: Icons.check_circle_outline,
          title: 'Acceso vigente',
          message: 'Vence: ${_ownerDate(until)} (hora local)',
          detail: 'Según la última comprobación.',
        ),
        const SizedBox(height: 16),
        Text('Mi perfil escolar', style: AccountPresentation.section(context)),
        const SizedBox(height: 8),
        _field(_alias, 'Alias escolar (opcional)', 'student-alias', maxLength: 40),
        Text('No escribas tu nombre completo ni otros datos personales.',
          style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: _busy ? null : _saveAlias,
          style: AccountPresentation.outlined(context), child: const Text('Guardar alias')),
        const Divider(height: 26),
        Text('Código de acceso', style: AccountPresentation.section(context)),
        const SizedBox(height: 8),
      ] else ...[
        if (_sessionId == null)
          Text('Introduce el código que te entregó el titular. No necesitas correo ni contraseña.',
            key: const ValueKey('student-inactive'),
            style: AccountPresentation.lead(context))
        else
          AccountNote(
            key: const ValueKey('student-inactive'),
            icon: Icons.info_outline,
            title: _student == null ? 'Vigencia sin verificar' : 'Acceso no vigente',
            message: _student == null ? 'Comprueba el estado.'
                : 'No hay un permiso estudiantil vigente.',
          ),
        const SizedBox(height: 12),
      ],
      _field(_code, 'Código docente', 'student-code', maxLength: 64, secret: true),
      FilledButton(onPressed: _busy ? null : _redeem,
        style: AccountPresentation.primary(context),
        child: Text(until == null ? 'Canjear código' : 'Canjear otro código')),
      if (_sessionId != null) ...[
        const SizedBox(height: 8),
        OutlinedButton(onPressed: _busy ? null : () => _reload(),
          style: AccountPresentation.outlined(context), child: const Text('Comprobar vigencia')),
        const Divider(height: 26),
        const AccountNote(
          icon: Icons.info_outline,
          title: 'Conserva tu sesión',
          message: 'Usa el mismo navegador. Si cierras sesión o borras sus datos, no podrás recuperarla.',
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          key: const ValueKey('student-logout'),
          onPressed: _busy ? null : _logout,
          style: AccountPresentation.outlined(context),
          icon: const Icon(Icons.logout_rounded, size: 19),
          label: const Text('Cerrar sesión estudiantil', textAlign: TextAlign.center),
        ),
      ],
    ]);
  }

  // These labels summarize the last server snapshot. The local clock is
  // only used to distinguish a scheduled start for display, never to grant access.
  String _codeStatus(TeacherCode code) {
    if (code.revokedAt != null) return 'Revocado';
    if (!code.canRotate) return 'Vencido';
    if (code.startsAt.isAfter(DateTime.now())) return 'Programado';
    return 'Vigente';
  }

  Widget _statusChip(TeacherCode code) {
    final scheme = Theme.of(context).colorScheme;
    final status = _codeStatus(code);
    final Color background;
    final Color foreground;
    final IconData icon;
    if (status == 'Revocado') {
      background = scheme.errorContainer;
      foreground = scheme.onErrorContainer;
      icon = Icons.block;
    } else if (status == 'Vigente') {
      background = scheme.primaryContainer;
      foreground = scheme.onPrimaryContainer;
      icon = Icons.check_circle_outline;
    } else if (status == 'Programado') {
      background = scheme.secondaryContainer;
      foreground = scheme.onSecondaryContainer;
      icon = Icons.schedule;
    } else {
      background = scheme.surfaceContainerHighest;
      foreground = scheme.onSurfaceVariant;
      icon = Icons.event_busy;
    }
    return DecoratedBox(
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 16, color: foreground),
          const SizedBox(width: 6),
          Flexible(child: Text(status, style: TextStyle(color: foreground, fontWeight: FontWeight.w600))),
        ]),
      ),
    );
  }

  String _ownerDate(DateTime timestamp) {
    final d = timestamp.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} · ${two(d.hour)}:${two(d.minute)}';
  }

  Widget _ownerActions(List<Widget> actions) => LayoutBuilder(
    builder: (context, constraints) {
      // Long labels and enlarged accessibility text get a full-width column.
      final narrow = constraints.maxWidth < 480 ||
          MediaQuery.textScalerOf(context).scale(16) > 20;
      if (narrow) {
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < actions.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            actions[i],
          ],
        ]);
      }
      return Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center,
        children: actions);
    },
  );

  void _toggleCreator() {
    if (_busy || _codes == null || _issued != null) return;
    setState(() {
      _clearRevealed();
      _creatorOpen = !_creatorOpen;
      _notice = null;
      _error = false;
    });
  }

  Widget _creatorForm() {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Crear código docente', style: theme.textTheme.titleLarge),
          const SizedBox(height: 16),
          _field(_course, 'Curso o grupo (sin nombres personales)', 'owner-course', maxLength: 80),
          _field(_seats, 'Cantidad de cupos', 'owner-seats', keyboard: TextInputType.number),
          _field(_start, 'Inicio (AAAA-MM-DD)', 'owner-start', keyboard: TextInputType.datetime),
          _field(_end, 'Último día incluido (AAAA-MM-DD)', 'owner-end', keyboard: TextInputType.datetime),
          const Text('Fechas en hora local. El código vence a medianoche después del último día incluido.'),
          const SizedBox(height: 14),
          _ownerActions([
            FilledButton(onPressed: _busy ? null : _issue, child: const Text('Generar código')),
            TextButton(onPressed: _busy ? null : _toggleCreator, child: const Text('Cerrar formulario')),
          ]),
        ]),
      ),
    );
  }

  Widget _issuedCard() => Card(
    color: Theme.of(context).colorScheme.secondaryContainer,
    child: Padding(padding: const EdgeInsets.all(16), child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Código disponible', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 6),
        const Text('Comparte el código solo con el curso. Puedes consultarlo nuevamente desde el listado.'),
        const SizedBox(height: 12),
        SelectableText(_issued!, key: const ValueKey('issued-code'),
          style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 10),
        _ownerActions([
          FilledButton.icon(onPressed: _busy ? null : _copyIssued,
            icon: const Icon(Icons.copy), label: const Text('Copiar código')),
          if (teacherCodeDownloadSupported)
            OutlinedButton.icon(onPressed: _busy ? null : () => _download(_issued),
              icon: const Icon(Icons.download), label: const Text('Descargar código')),
          TextButton.icon(onPressed: _busy ? null : _hideIssued,
            icon: const Icon(Icons.visibility_off), label: const Text('Ocultar código')),
        ]),
      ],
    )),
  );

  Widget _teacherCard(TeacherCode code) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final protectedCode = code.revokedAt == null && code.canReveal;
    final shown = protectedCode && _revealedId == code.id && _revealed != null;
    final locked = _busy || _issued != null;
    final available = code.capacity - code.used;
    return Card(
      key: ValueKey('teacher-code-${code.id}'),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween, spacing: 12, runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(code.course, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
              _statusChip(code),
            ],
          ),
          const SizedBox(height: 14),
          Text('Canjes: ${code.used} / ${code.capacity}', style: theme.textTheme.titleMedium),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(value: code.used / code.capacity, minHeight: 7),
          ),
          const SizedBox(height: 6),
          Text(code.revokedAt != null || !code.canRotate
              ? 'No admite nuevos canjes'
              : available == 0 ? 'Sin cupos disponibles' : 'Cupos disponibles: $available',
            style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 12),
          Wrap(spacing: 22, runSpacing: 8, children: [
            Text('Inicio: ${_ownerDate(code.startsAt)}'),
            Text('Fin del acceso: ${_ownerDate(code.expiresAt)}'),
          ]),
          if (code.revokedAt != null) ...[
            const SizedBox(height: 8),
            Text('Revocado el ${_ownerDate(code.revokedAt!)}',
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
          ],
          if (protectedCode) ...[
            const SizedBox(height: 16),
            DecoratedBox(
              decoration: BoxDecoration(color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12)),
              child: Padding(padding: const EdgeInsets.all(12), child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Código docente', style: theme.textTheme.labelLarge),
                  const SizedBox(height: 8),
                  if (shown)
                    SelectableText(_revealed!, key: ValueKey('revealed-code-${code.id}'),
                      style: theme.textTheme.titleLarge?.copyWith(fontFamily: 'monospace'))
                  else
                    Text('•••• •••• •••• •••• ••••', key: ValueKey('masked-code-${code.id}'),
                      style: theme.textTheme.titleLarge),
                  const SizedBox(height: 10),
                  _ownerActions([
                    if (shown) ...[
                      OutlinedButton.icon(onPressed: locked ? null : () => setState(_clearRevealed),
                        icon: const Icon(Icons.visibility_off), label: const Text('Ocultar código vigente')),
                      FilledButton.icon(onPressed: locked ? null : () => _copyRevealed(code.id),
                        icon: const Icon(Icons.copy), label: const Text('Copiar código')),
                      if (teacherCodeDownloadSupported)
                        OutlinedButton.icon(onPressed: locked ? null : () => _download(_revealed),
                          icon: const Icon(Icons.download), label: const Text('Descargar código')),
                    ] else
                      FilledButton.tonalIcon(onPressed: locked ? null : () => _reveal(code),
                        icon: const Icon(Icons.visibility), label: const Text('Mostrar código')),
                  ]),
                ],
              )),
            ),
          ] else if (code.revokedAt == null && code.canRotate) ...[
            const SizedBox(height: 16),
            Text('Código anterior sin copia recuperable. Regenera una vez para poder volver a consultarlo.',
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
          ],
          const SizedBox(height: 12),
          const Divider(),
          Text('Gestión del código', style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          _ownerActions([
            if (code.revokedAt == null && code.canRotate)
              OutlinedButton.icon(onPressed: locked ? null : () => _rotate(code),
                icon: const Icon(Icons.autorenew), label: const Text('Regenerar código')),
            if (code.revokedAt == null)
              OutlinedButton.icon(onPressed: locked ? null : () => _revoke(code),
                style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
                icon: const Icon(Icons.block), label: const Text('Revocar código')),
            OutlinedButton.icon(
              key: ValueKey('archive-code-${code.id}'),
              onPressed: locked ? null : () => _archive(code),
              style: OutlinedButton.styleFrom(
                foregroundColor: scheme.error, minimumSize: const Size(0, 48)),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Eliminar código', textAlign: TextAlign.center),
            ),
          ]),
        ]),
      ),
    );
  }

  Widget _ownerContent() {
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Códigos docentes', style: AccountPresentation.heading(context)),
      const SizedBox(height: 16),
      if (_codes == null && _issued == null) ...[
        const Text('El listado no está autorizado o no se ha podido verificar. Solo el titular designado puede gestionar códigos.'),
        TextButton(onPressed: _busy ? null : () => context.go(AppRoutes.account), child: const Text('Ir a Cuenta')),
      ],
      if (_issued != null) ...[
        _issuedCard(),
        const SizedBox(height: 12),
      ],
      _ownerActions([
        if (_codes != null)
          FilledButton.icon(onPressed: _busy || _issued != null ? null : _toggleCreator,
            icon: Icon(_creatorOpen ? Icons.remove : Icons.add),
            label: Text(_creatorOpen ? 'Ocultar formulario' : 'Nuevo código')),
        OutlinedButton.icon(onPressed: _busy || _issued != null ? null : () => _reload(),
          icon: const Icon(Icons.refresh), label: const Text('Actualizar listado')),
      ]),
      if (_codes != null) ...[
        if (_issued == null && _creatorOpen) ...[
          const SizedBox(height: 12),
          _creatorForm(),
        ],
        const SizedBox(height: 24),
        Text('Cursos y códigos (${_codes!.length})', style: theme.textTheme.titleLarge),
        const SizedBox(height: 4),
        Text('Estado según la última consulta · Fechas en hora local',
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        const SizedBox(height: 12),
        if (_codes!.isEmpty)
          const Text('No hay códigos en el listado. Selecciona Nuevo código para crear uno.'),
        for (final code in _codes!) ...[
          _teacherCard(code),
          const SizedBox(height: 10),
        ],
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AccountBackBar(
      tooltip: 'Volver a Cuenta',
      onBack: _busy ? null : () => context.go(AppRoutes.account),
    ),
    body: SafeArea(
      child: Align(
        alignment: widget.ownerMode ? Alignment.topCenter : Alignment.center,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: widget.ownerMode ? 940 : 600),
            child: Card(
              margin: EdgeInsets.zero,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (_busy) const LinearProgressIndicator(),
                  if (_notice != null) Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Semantics(liveRegion: true, child: Text(_notice!,
                      style: TextStyle(color: _error ? Theme.of(context).colorScheme.error : null))),
                  ),
                  if (!_ready)
                    TextButton(onPressed: _busy ? null : _initialize, child: const Text('Comprobar conexión'))
                  else if (widget.ownerMode) _ownerContent() else _studentContent(),
                  const Divider(height: 24),
                  FilledButton.tonalIcon(
                    key: const ValueKey('student-return-catalog'),
                    onPressed: _busy ? null : () => context.go(AppRoutes.catalog),
                    style: AccountPresentation.tonal(context),
                    icon: const Icon(Icons.grid_view_rounded, size: 18),
                    label: const Text('Continuar al catálogo', textAlign: TextAlign.center),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
