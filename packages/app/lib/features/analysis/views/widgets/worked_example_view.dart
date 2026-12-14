import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Ejemplo curado. No genera respuestas por IA ni modifica el progreso.
class WorkedExampleView extends StatefulWidget {
  static const imageUrl = 'https://thumb.wikimedia.org/wikipedia/commons/thumb/d/dc/Albrecht_D%C3%BCrer_-_1500_self-portrait_%28High_resolution_and_detail%29.jpg/960px-Albrecht_D%C3%BCrer_-_1500_self-portrait_%28High_resolution_and_detail%29.jpg';
  static const museumUrl = 'https://www.sammlung.pinakothek.de/en/artwork/Qlx2QpQ4Xq';
  static const fileUrl = 'https://commons.wikimedia.org/wiki/File:Albrecht_D%C3%BCrer_-_1500_self-portrait_(High_resolution_and_detail).jpg';
  static const contextUrl = 'https://smarthistory.org/albrecht-durer-self-portrait-1500/';
  static const methodUrl = 'https://doi.org/10.1093/oxfordhb/9780199252466.013.0007';
  static const correctiveUrl = 'https://doi.org/10.1080/23753234.2024.2322546';
  static const licenseUrl = 'https://creativecommons.org/publicdomain/zero/1.0/';
  final ImageProvider imageProvider;
  const WorkedExampleView({super.key, this.imageProvider = const NetworkImage(imageUrl)});

  @override
  State<WorkedExampleView> createState() => _WorkedExampleViewState();
}

class _ExampleStep {
  final String label, title, question, example, model, evidence, reflection;
  const _ExampleStep(this.label, this.title, this.question, this.example, this.model, this.evidence, this.reflection);
}

const _steps = [
  _ExampleStep('1. Formal', 'Descripción preiconográfica',
    '¿Cómo se organiza la figura y qué recursos visuales dirigen la mirada?',
    'Veo un rostro frontal, centrado y rodeado de rizos. El fondo casi negro resalta la cara y la mano. La mano rompe un poco la simetría.',
    'El eje vertical del rostro, la estabilidad de los hombros y la delimitación de la figura crean una organización aproximadamente simétrica y cerrada. El contraste luminoso entre rostro, mano y fondo establece focos de atención. La precisión de los contornos y el tratamiento del cabello y la piel del manto hacen visibles las texturas.',
    '1. Eje vertical del rostro. 2. Mirada y rostro iluminados. 3. Mano en contraste con el manto oscuro.',
    'Distingue una observación verificable (el fondo es oscuro) de un efecto interpretado (el contraste dirige la mirada).'),
  _ExampleStep('2. Iconográfico', 'Identificación de temas y convenciones',
    '¿A qué tradición visual recuerda la postura? ¿Qué permite identificar al retratado?',
    'La mirada frontal y la mano me recuerdan imágenes de Cristo. También hay letras y una fecha que indican que se trata del pintor.',
    'La frontalidad y el gesto evocan convenciones de Cristo Salvador, tal como propone la ficha museográfica. La mano, sin embargo, toca el manto y no reproduce literalmente el gesto de bendición. El monograma AD, la fecha y el texto latino identifican la obra como un autorretrato de Durero.',
    '1. Mirada frontal. 2. Mano sobre el manto. 3. Monograma y fecha a la izquierda; inscripción a la derecha.',
    'Una semejanza iconográfica no convierte automáticamente al personaje en Cristo. Contrasta la pose con la inscripción.'),
  _ExampleStep('3. Iconológico', 'Interpretación cultural e histórica',
    '¿Qué puede comunicar el autorretrato acerca de la identidad y la valoración del artista?',
    'El artista parece querer afirmar su identidad. No solo muestra cómo se ve, sino que destaca su mirada, su mano y su nombre.',
    'En el contexto del Renacimiento del norte de Europa, la obra puede interpretarse como una afirmación de la dignidad intelectual y creativa del artista. La mirada y la mano vinculan observación y creación, mientras las inscripciones afirman la autoría. Esta lectura es una hipótesis argumentada, no una prueba de las intenciones privadas de Durero ni de un cambio social universal.',
    '1. Mirada: observación. 2. Mano: actividad creadora. 3. Inscripciones: identidad y autoría.',
    'Une un elemento visual, una referencia histórica y una conclusión razonada. Evita atribuir pensamientos que no están documentados.'),
  _ExampleStep('4. Verificación', 'Principios correctivos y reflexión',
    '¿Qué datos sostienen tu interpretación y qué aspectos requieren contrastación?',
    'Puedo verificar la fecha y el nombre del pintor. Compararé la postura con imágenes religiosas y revisaré la ficha del museo para no confundir una interpretación con un hecho.',
    'La fecha y la edad se pueden contrastar con las inscripciones y la ficha del museo (inventario 537). La relación con Cristo Salvador está respaldada por la lectura museográfica, pero no convierte el retrato en una imagen devocional. La dignidad del artista es una interpretación histórica razonada, no una intención privada demostrada. Los tres controles que aparecen abajo te ayudan a justificar cada afirmación.',
    '1. Fecha y monograma. 2. Inscripción de autoría y edad. La ficha del museo permite corroborarlos.',
    'Revisa tu propio texto: ¿qué veo, qué identifico, qué interpreto y cómo lo compruebo? Una respuesta distinta también puede ser válida si está fundamentada.'),
];

class _WorkedExampleViewState extends State<WorkedExampleView> {
  int _step = 0;
  bool _showEvidence = true;
  bool _showModel = false;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _select(int index) {
    setState(() { _step = index; _showModel = false; });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final step = _steps[_step];
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.close), tooltip: 'Volver al análisis', onPressed: () => Navigator.of(context).pop()),
        toolbarHeight: 82,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Aprende con un ejemplo', style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w700)),
            Text('Autorretrato a los 28 años', key: const ValueKey('worked-example-full-title'), style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, fontSize: 19), softWrap: true),
          ],
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _intro(theme),
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, runSpacing: 4, children: List.generate(_steps.length, (i) => ChoiceChip(
                    label: Text(_steps[i].label), selected: _step == i, onSelected: (_) => _select(i),
                  ))),
                  const SizedBox(height: 16),
                  LayoutBuilder(builder: (context, constraints) {
                    final visual = _visual(step);
                    final explanation = _explanation(step, theme);
                    if (constraints.maxWidth >= 740) {
                      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Expanded(flex: 4, child: visual), const SizedBox(width: 24), Expanded(flex: 6, child: explanation),
                      ]);
                    }
                    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [visual, const SizedBox(height: 16), explanation]);
                  }),
                  const SizedBox(height: 16),
                  Wrap(alignment: WrapAlignment.spaceBetween, spacing: 12, runSpacing: 8, children: [
                    OutlinedButton(onPressed: _step == 0 ? null : () => _select(_step - 1), child: const Text('Anterior')),
                    FilledButton(onPressed: _step == 3 ? () => Navigator.of(context).pop() : () => _select(_step + 1), child: Text(_step == 3 ? 'Volver a mi análisis' : 'Siguiente nivel')),
                  ]),
                  const Divider(height: 32),
                  Text('Fuentes para profundizar', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  Text('Consulta las fuentes para comprobar tus ideas. Cada una cumple una función distinta.', style: theme.textTheme.bodyMedium),
                  _source('Ficha de la Alte Pinakothek', WorkedExampleView.museumUrl, 'Fuente primaria museográfica · datos técnicos, inscripción e interpretación de la postura.'),
                  _source('Smarthistory · Durero, 1500', WorkedExampleView.contextUrl, 'Historia del arte · explicación de la frontalidad y del contexto del autorretrato.'),
                  _source('Oxford Handbook · Iconografía', WorkedExampleView.methodUrl, 'Referencia académica · los tres niveles de Panofsky. El texto completo puede requerir acceso.'),
                  _source('Principios correctivos de Panofsky', WorkedExampleView.correctiveUrl, 'Estudio académico de 2024 · contrastación de estilo, tipos y contexto cultural.'),
                  const Divider(height: 32),
                  Text('Derechos de la reproducción', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  Text('Obra en dominio público. Fotografía de Fooh2017, Wikimedia Commons, CC0 1.0. Las marcas son anotaciones didácticas de Analiza, no parte de la pintura.', style: theme.textTheme.bodySmall?.copyWith(height: 1.5)),
                  _source('Archivo exacto de Wikimedia Commons', WorkedExampleView.fileUrl, 'Identifica la fotografía utilizada en este ejemplo.'),
                  _source('Declaración CC0 1.0', WorkedExampleView.licenseUrl, 'Explica las condiciones de la declaración CC0.'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _visual(_ExampleStep step) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 350),
        child: AspectRatio(
          aspectRatio: 4130 / 5710,
          child: Image(
            image: widget.imageProvider,
            fit: BoxFit.fill,
            frameBuilder: (context, child, frame, sync) {
              if (frame == null && !sync) return const Center(child: Text('Cargando reproducción…'));
              return Stack(fit: StackFit.expand, children: [
                child,
                if (_showEvidence) IgnorePointer(child: CustomPaint(painter: _EvidencePainter(_step))),
              ]);
            },
            errorBuilder: (context, error, stack) => const Center(child: Padding(
              padding: EdgeInsets.all(16), child: Text('No se pudo cargar la reproducción. Consulta el archivo original en Fuentes.', textAlign: TextAlign.center),
            )),
          ),
        ),
      )),
      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Mostrar evidencias visuales'), value: _showEvidence, onChanged: (v) => setState(() => _showEvidence = v)),
      Text(step.evidence, style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.5)),
    ]);
  }

  Widget _intro(ThemeData theme) {
    final colors = theme.colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Alberto Durero · 1500', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 4),
      Text('Óleo sobre tabla de tilo · 67,1 × 48,9 cm · Alte Pinakothek, Múnich', style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant, height: 1.4)),
      const SizedBox(height: 12),
      _panel(theme, 'Conoce la obra', Icons.auto_stories_outlined,
        'Imagina que tienes 28 años y quieres dejar una imagen de ti para el futuro. En 1500, Durero se pintó mirando de frente, con una mano sobre su abrigo de piel y su nombre escrito junto al rostro. La postura recuerda imágenes religiosas que sus contemporáneos conocían. ¿Por qué usar esa forma de presentarse en un autorretrato? Vamos a descubrirlo mirando la pintura, paso a paso.',
        colors.surfaceContainerLow),
      const SizedBox(height: 8),
      Text('Ejemplo didáctico curado. No es una evaluación automática de tus respuestas.', style: theme.textTheme.labelMedium?.copyWith(color: colors.onSurfaceVariant)),
    ]);
  }

  Widget _panel(ThemeData theme, String label, IconData icon, String body, Color background, {bool emphatic = false, Key? key}) {
    final colors = theme.colorScheme;
    final ink = emphatic ? colors.onPrimaryContainer : colors.onSurface;
    return Container(
      key: key,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(12), border: Border.all(color: colors.outlineVariant)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 21, color: emphatic ? ink : colors.primary),
          const SizedBox(width: 9),
          Expanded(child: Text(label, style: theme.textTheme.titleSmall?.copyWith(fontSize: 15, fontWeight: FontWeight.w800, color: ink))),
        ]),
        const SizedBox(height: 10),
        Text(body, style: theme.textTheme.bodyLarge?.copyWith(fontSize: 16, height: 1.48, color: ink, fontWeight: emphatic ? FontWeight.w600 : FontWeight.w400)),
      ]),
    );
  }

  Widget _explanation(_ExampleStep step, ThemeData theme) {
    final colors = theme.colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('NIVEL ${_step + 1} DE 4', style: theme.textTheme.labelLarge?.copyWith(color: colors.primary, fontWeight: FontWeight.w800, letterSpacing: 1)),
      const SizedBox(height: 6),
      Text(step.title, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 16),
      _panel(theme, 'Pregunta de la guía', Icons.help_outline, step.question, colors.primaryContainer, emphatic: true, key: const ValueKey('worked-question')),
      const SizedBox(height: 12),
      _panel(theme, 'Respuesta de ejemplo', Icons.edit_note, step.example, colors.surfaceContainerLow, key: const ValueKey('worked-student-answer')),
      const SizedBox(height: 12),
      FilledButton.tonalIcon(key: const ValueKey('worked-example-model-toggle'), onPressed: () => setState(() => _showModel = !_showModel), icon: const Icon(Icons.compare_arrows), label: Text(_showModel ? 'Ocultar respuesta modelo' : 'Comparar con respuesta modelo', textAlign: TextAlign.center)),
      if (_showModel) ...[
        const SizedBox(height: 12),
        _panel(theme, 'Respuesta modelo fundamentada', Icons.fact_check_outlined, step.model, colors.surfaceContainerHigh, key: const ValueKey('worked-model-answer')),
      ],
      if (_step == 0) ...[
        const SizedBox(height: 16),
        ExpansionTile(title: Text('Los cinco pares de Wölfflin', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)), childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12), children: [
          _pair(theme, 'Lineal / pictórico', 'Predominan los contornos definidos y el detalle, aunque la luz modela el volumen.'),
          _pair(theme, 'Superficie / profundidad', 'La figura se presenta en planos relativamente frontales, con profundidad por modelado y superposición.'),
          _pair(theme, 'Forma cerrada / abierta', 'La estabilidad axial y la delimitación del retrato favorecen la forma cerrada, aunque el busto alcanza el borde.'),
          _pair(theme, 'Multiplicidad / unidad', 'Cabello, rostro, mano e inscripciones se distinguen, pero se integran en una imagen coherente.'),
          _pair(theme, 'Claridad absoluta / relativa', 'Los rasgos y detalles están definidos; las sombras del fondo y el manto introducen zonas menos claras.'),
          Text('Son tendencias comparativas, no etiquetas rígidas.', style: theme.textTheme.bodySmall),
        ]),
      ],
      if (_step == 3) ...[
        const SizedBox(height: 16),
        Text('Tres controles para comprobar tu análisis', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        _panel(theme, '1. Historia del estilo', Icons.visibility_outlined, 'Mira la pose frontal, el fondo y la precisión de los detalles. Contrástalos con otros retratos de la época. No confundas la apariencia que observas con una intención del pintor. Consulta la explicación de Smarthistory.', colors.surfaceContainerLow),
        const SizedBox(height: 10),
        _panel(theme, '2. Historia de los tipos', Icons.collections_bookmark_outlined, 'Compara la mirada y la mano con las convenciones de Cristo Salvador. La Alte Pinakothek identifica esa referencia visual. Busca también las diferencias: Durero toca el abrigo y firma su propio retrato. La semejanza no prueba que sea Cristo.', colors.surfaceContainerLow),
        const SizedBox(height: 10),
        _panel(theme, '3. Historia de los símbolos culturales', Icons.history_edu, 'Relaciona el nombre, la edad, la mirada y la mano con la valoración del artista en el Renacimiento. La ficha del museo relaciona mirada y mano con ver y crear. La lectura sobre la dignidad artística es una hipótesis que debes sostener con fuentes, no una certeza acerca de lo que Durero pensaba.', colors.surfaceContainerLow),
        const SizedBox(height: 10),
        Text('Estos controles atraviesan los tres niveles de Panofsky. Analiza los reúne en un cuarto paso didáctico de revisión.', style: theme.textTheme.bodySmall?.copyWith(height: 1.5)),
      ],
      const SizedBox(height: 16),
      _panel(theme, '¿Cómo fundamentar mi respuesta?', Icons.lightbulb_outline, step.reflection, colors.surfaceContainerLow),
    ]);
  }

  Widget _pair(ThemeData theme, String title, String body) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      Text(body, style: theme.textTheme.bodyMedium?.copyWith(height: 1.45)),
    ]),
  );

  Widget _source(String label, String url, String purpose) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(border: Border.all(color: theme.colorScheme.outlineVariant), borderRadius: BorderRadius.circular(10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 5),
          Text(purpose, style: theme.textTheme.bodySmall?.copyWith(height: 1.45, color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 6),
          SelectableText(url, style: theme.textTheme.bodySmall?.copyWith(fontSize: 11, height: 1.4, color: theme.colorScheme.primary)),
          TextButton.icon(icon: const Icon(Icons.copy, size: 16), label: const Text('Copiar enlace'), onPressed: () async {
            await Clipboard.setData(ClipboardData(text: url));
            if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enlace copiado. Ábrelo en tu navegador.')));
          }),
        ]),
      ),
    );
  }

}

/// Coordenadas relativas a la reproducción completa acreditada (no a la pantalla).
class _EvidencePainter extends CustomPainter {
  final int step;
  const _EvidencePainter(this.step);
  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()..color = const Color(0xFFFFDA73)..style = PaintingStyle.stroke..strokeWidth = 2.4;
    final shadow = Paint()..color = Colors.black..style = PaintingStyle.stroke..strokeWidth = 5;
    void number(String label, double x, double y) {
      final center = Offset(size.width*x, size.height*y);
      canvas.drawCircle(center, 10, Paint()..color = const Color(0xFF17130D));
      canvas.drawCircle(center, 10, ink);
      final text = TextPainter(text: TextSpan(text: label, style: const TextStyle(color: Color(0xFFFFDA73), fontSize: 12, fontWeight: FontWeight.bold)), textDirection: TextDirection.ltr)..layout();
      text.paint(canvas, center - Offset(text.width/2, text.height/2));
      text.dispose();
    }
    void rect(double x, double y, double w, double h) {
      final r = Rect.fromLTWH(size.width*x, size.height*y, size.width*w, size.height*h);
      canvas.drawRect(r, shadow); canvas.drawRect(r, ink);
    }
    void axis() {
      final a = Offset(size.width*.48, size.height*.06);
      final b = Offset(size.width*.48, size.height*.60);
      canvas.drawLine(a, b, shadow); canvas.drawLine(a, b, ink);
    }
    if (step == 0) { axis(); number('1', .48, .075); }
    if (step != 3) {
      rect(.38,.21,.24,.12); number(step == 0 ? '2' : '1', .38, .21);
      rect(.27,.76,.32,.23); number(step == 0 ? '3' : '2', .27, .76);
    }
    if (step != 0) {
      rect(.065,.21,.075,.065); number(step == 3 ? '1' : '3', .065,.21);
      rect(.735,.21,.21,.09); number(step == 3 ? '2' : '3', .735,.21);
    }
  }
  @override
  bool shouldRepaint(covariant _EvidencePainter oldDelegate) => oldDelegate.step != step;
}
