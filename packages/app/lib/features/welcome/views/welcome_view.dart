import 'package:art_analyst_app/features/account/views/patron_session_boundary.dart';
import 'package:flutter/material.dart';
import '../../../core/access_policy.dart';
import '../../../core/router/app_routes.dart';
import '../../account/data/access_resolver.dart';
import '../../account/views/education_access_boundary.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:art_analyst_app/core/widgets/app_logo.dart';
import 'package:art_analyst_app/core/utils/url_helper.dart';
import 'package:art_analyst_app/features/catalog/cubit/catalog_cubit.dart';

/// Pantalla de inicio inmersiva de Analiza / ArtenlaClase.
/// Presenta el propósito pedagógico de la app con estética de museo oscuro cálido,
/// retrato de Van Gogh integrado en cabecera, 3 tarjetas interactivas conectadas
/// a las funciones principales y acceso directo al catálogo.
class WelcomeView extends StatelessWidget {
  final AccessReadGateway? educationGateway;
  const WelcomeView({super.key, this.educationGateway});

  static const Color _bgDark = Color(0xFF150E0A);
  static const Color _bgMid = Color(0xFF1D140E);
  static const Color _accentLight = Color(0xFFEE9336);
  static const Color _accentMain = Color(0xFFDF7A20);
  static const Color _accentDeep = Color(0xFFC25E12);

  void _enterCatalog(BuildContext context, {bool openMuseums = false}) {
    if (openMuseums && educationGateway != null) {
      context.go('${AppRoutes.catalog}?seccion=museos');
      return;
    }
    context.read<CatalogCubit>().setMuseumSearchMode(openMuseums);
    context.go(AppRoutes.catalog);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final isWide = size.width >= 820;

    return Scaffold(
      backgroundColor: _bgDark,
      body: Stack(
        children: [
          // 1. Fondo degradado cálido + curvas sutiles de contorno
          Positioned.fill(
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [_bgDark, _bgMid, _bgDark],
                ),
              ),
              child: CustomPaint(
                painter: _AmbientLinesPainter(),
              ),
            ),
          ),

          // 2. Retrato de Van Gogh integrado en la esquina superior derecha (sin bordes ni líneas)
          Positioned(
            top: 0,
            right: 0,
            child: ClipRect(
              child: SizedBox(
                width: isWide ? (size.width * 0.48).clamp(380.0, 640.0) : size.width,
                height: isWide ? 470 : 370,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Padding(
                      padding: EdgeInsets.only(left: isWide ? 40 : size.width * 0.24),
                      child: const _LocalArtImage(
                        assetPath: 'assets/images/van_gogh.jpg',
                        fit: BoxFit.cover,
                        alignment: Alignment(0.18, -0.35),
                      ),
                    ),
                    // Difuminado izquierdo continuo (elimina cualquier línea vertical de borde)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          stops: const [0.0, 0.28, 0.52, 0.80, 1.0],
                          colors: [
                            _bgDark,
                            _bgDark,
                            _bgDark.withOpacity(0.75),
                            _bgDark.withOpacity(0.15),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                    // Difuminado superior e inferior (elimina cualquier línea blanca arriba)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: const [0.0, 0.14, 0.62, 1.0],
                          colors: [
                            _bgDark,
                            Colors.transparent,
                            _bgDark.withOpacity(0.18),
                            _bgDark,
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // 3. Olas orgánicas inferiores en tono ámbar / terracota
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 82,
            child: IgnorePointer(
              child: CustomPaint(
                painter: _BottomWavesPainter(),
              ),
            ),
          ),

          // 4. Contenido principal desplazable y adaptable (móvil y escritorio)
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: isWide ? 980 : 500),
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    isWide ? 36 : 20,
                    isWide ? 24 : 14,
                    isWide ? 36 : 20,
                    72,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Cabecera de marca: Logo + Analiza / ArtenlaClase
                      _buildBrandHeader(context),

                      SizedBox(height: isWide ? 42 : 26),

                      // Bloque Hero + Tarjetas (en escritorio 2 columnas, en móvil vertical fiel al diseño)
                      if (isWide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 5,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _buildHeroCopy(isWide: true),
                                  const SizedBox(height: 32),
                                  _buildPrimaryCta(context, fullWidth: false),
                                ],
                              ),
                            ),
                            const SizedBox(width: 36),
                            Expanded(
                              flex: 6,
                              child: _buildFeatureCards(context),
                            ),
                          ],
                        )
                      else ...[
                        _buildHeroCopy(isWide: false),
                        const SizedBox(height: 20),
                        _buildFeatureCards(context),
                        const SizedBox(height: 20),
                        _buildPrimaryCta(context, fullWidth: true),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBrandHeader(BuildContext context) {
    return Row(
      children: [
        const AppLogo(size: 50, color: Colors.white),
        const SizedBox(width: 12),
        Container(
          width: 1,
          height: 36,
          color: Colors.white.withOpacity(0.28),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => openExternalUrl(
              context,
              'https://www.artenlaclase.cl',
              title: 'www.artenlaclase.cl',
            ),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'ANALIZA',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      height: 1.08,
                      letterSpacing: 0.2,
                    ),
                  ),
                  Text(
                    'Arte en la Clase',
                    style: TextStyle(
                      color: Color(0xFFE8DED5),
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      height: 1.15,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const PatronHeaderAction(),
      ],
    );
  }

  Widget _buildHeroCopy({required bool isWide}) {
    final titleSize = isWide ? 38.0 : 30.0;
    final highlightSize = isWide ? 42.0 : 33.0;

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: isWide ? 420 : 285),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Aprende, explora',
            style: TextStyle(
              color: Colors.white,
              fontSize: titleSize,
              fontWeight: FontWeight.w300,
              height: 1.12,
              letterSpacing: -0.3,
            ),
          ),
          RichText(
            text: TextSpan(
              style: TextStyle(
                color: Colors.white,
                fontSize: titleSize,
                height: 1.12,
                letterSpacing: -0.3,
              ),
              children: const [
                TextSpan(text: 'y ', style: TextStyle(fontWeight: FontWeight.w300)),
                TextSpan(text: 'analiza', style: TextStyle(fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'obras de arte',
            style: TextStyle(
              color: _accentLight,
              fontSize: highlightSize,
              fontWeight: FontWeight.w800,
              height: 1.08,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 14),
          Container(
            width: 58,
            height: 3.5,
            decoration: BoxDecoration(
              color: _accentMain,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Una app para descubrir, profundizar y apreciar el arte a través del análisis.',
            style: TextStyle(
              color: Colors.white.withOpacity(0.86),
              fontSize: isWide ? 16 : 14.5,
              height: 1.42,
              fontWeight: FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFeatureCards(BuildContext context) {
    final reader = educationGateway;
    if (reader == null) return _featureCards(context, null);
    return EducationAccessBoundary(
      gateway: reader,
      builder: (context, snapshot, _) => _featureCards(context, snapshot),
    );
  }

  Widget _featureCards(BuildContext context, AccessSnapshot? snapshot) {
    bool locked(AccessFeature feature) => snapshot != null &&
        educationPolicy.decide(snapshot, feature) != AccessDecision.allowed;
    return Column(
      children: [
        _WelcomeFeatureCard(
          icon: Icons.menu_book_rounded,
          title: 'Explora un catálogo\nde obras maestras de dominio público',
          subtitle: 'Desde los grandes artistas hasta obras imperdibles.',
          imageAsset: 'assets/images/vermeer.jpg',
          imageAlignment: const Alignment(0, -0.35),
          onTap: () => _enterCatalog(context, openMuseums: false),
        ),
        const SizedBox(height: 12),
        _WelcomeFeatureCard(
          key: const ValueKey('welcome-study'),
          locked: locked(AccessFeature.study),
          icon: Icons.search_rounded,
          title: 'Analiza obras con\nherramientas especializadas',
          subtitle: 'Descubre su contexto, estilo y significado.',
          imageAsset: 'assets/images/monet.jpg',
          imageAlignment: Alignment.center,
          onTap: () => context.go(AppRoutes.study),
        ),
        const SizedBox(height: 12),
        _WelcomeFeatureCard(
          key: const ValueKey('welcome-museums'),
          locked: locked(AccessFeature.openMuseums),
          icon: Icons.account_balance_rounded,
          title: 'Conoce museos\ny colecciones',
          subtitle: 'Recorre instituciones y amplía tu mirada.',
          imageAsset: 'assets/images/friedrich.jpg',
          imageAlignment: const Alignment(0, -0.2),
          onTap: () => _enterCatalog(context, openMuseums: true),
        ),
      ],
    );
  }

  Widget _buildPrimaryCta(BuildContext context, {required bool fullWidth}) {
    final button = Container(
      width: fullWidth ? double.infinity : 270,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [_accentLight, _accentMain, _accentDeep],
        ),
        borderRadius: BorderRadius.circular(32),
        boxShadow: [
          BoxShadow(
            color: _accentMain.withOpacity(0.42),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(32),
          onTap: () => _enterCatalog(context, openMuseums: false),
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 28, vertical: 15),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Comenzar',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17.5,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.3,
                  ),
                ),
                SizedBox(width: 8),
                Icon(Icons.chevron_right_rounded, color: Colors.white, size: 24),
              ],
            ),
          ),
        ),
      ),
    );

    return Column(
      crossAxisAlignment: fullWidth ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: fullWidth ? 18 : 0),
          child: button,
        ),
        const SizedBox(height: 12),
        TextButton(
          onPressed: () => _enterCatalog(context, openMuseums: false),
          child: Text(
            'Saltar introducción',
            style: TextStyle(
              color: Colors.white.withOpacity(0.68),
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

class _WelcomeFeatureCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String imageAsset;
  final Alignment imageAlignment;
  final VoidCallback onTap;
  final bool locked;

  const _WelcomeFeatureCard({
    super.key,
    this.locked = false,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.imageAsset,
    required this.imageAlignment,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    const cardBg = Color(0xFF241A13);

    return Material(
      color: cardBg.withOpacity(0.94),
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 106),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withOpacity(0.11)),
          ),
          child: Stack(
            children: [
              // Imagen decorativa a la derecha con fundido suave hacia la izquierda
              Positioned(
                top: 0,
                bottom: 0,
                right: 0,
                width: 150,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _LocalArtImage(
                      assetPath: imageAsset,
                      fit: BoxFit.cover,
                      alignment: imageAlignment,
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          stops: const [0.0, 0.42, 1.0],
                          colors: [
                            cardBg,
                            cardBg.withOpacity(0.35),
                            Colors.black.withOpacity(0.22),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Contenido principal: ícono + textos + botón flecha
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: const Color(0xFF3E291A),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFFDF7A20).withOpacity(0.25),
                        ),
                      ),
                      child: Icon(icon, color: const Color(0xFFF6E6D8), size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 64),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              title,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14.5,
                                fontWeight: FontWeight.bold,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              subtitle,
                              style: TextStyle(
                                color: Colors.white.withOpacity(0.75),
                                fontSize: 11.8,
                                height: 1.3,
                              ),
                            ),
                            if (locked) ...[
                              const SizedBox(height: 6),
                              const Text('Acceso con vigencia',
                                style: TextStyle(
                                  color: Color(0xFFFFC78E),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                )),
                            ],
                          ],
                        ),
                      ),
                    ),
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: const Color(0xFF24170F).withOpacity(0.82),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFFEE9336).withOpacity(0.65),
                          width: 1.2,
                        ),
                      ),
                      child: Tooltip(
                        message: locked ? 'Requiere acceso vigente' : 'Abrir',
                        child: Icon(
                          locked ? Icons.lock_outline_rounded : Icons.chevron_right_rounded,
                          color: const Color(0xFFF6E6D8),
                          size: 20,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Cargador de imagen local con respaldo automático para ejecución en monorepo.
class _LocalArtImage extends StatelessWidget {
  final String assetPath;
  final BoxFit fit;
  final Alignment alignment;

  const _LocalArtImage({
    required this.assetPath,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
  });

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      assetPath,
      fit: fit,
      alignment: alignment,
      errorBuilder: (context, error, stackTrace) {
        return Image.asset(
          assetPath,
          package: 'art_analyst_app',
          fit: fit,
          alignment: alignment,
          errorBuilder: (context2, error2, stackTrace2) {
            return const ColoredBox(color: Color(0xFF2B1D14));
          },
        );
      },
    );
  }
}

/// Líneas curvas sutiles de fondo estilo editorial de museo.
class _AmbientLinesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFDF7A20).withOpacity(0.08)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    final path1 = Path()
      ..moveTo(-20, size.height * 0.14)
      ..quadraticBezierTo(size.width * 0.25, size.height * 0.08, size.width * 0.45, size.height * 0.28);
    canvas.drawPath(path1, paint);

    final path2 = Path()
      ..moveTo(-20, size.height * 0.78)
      ..quadraticBezierTo(size.width * 0.35, size.height * 0.72, size.width * 0.72, size.height * 0.90)
      ..quadraticBezierTo(size.width * 0.92, size.height * 0.96, size.width + 20, size.height * 0.84);
    canvas.drawPath(path2, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Doble ola orgánica inferior en tonos naranja ámbar y terracota profundo.
class _BottomWavesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    // Ola trasera más clara
    final backPath = Path()
      ..moveTo(0, size.height * 0.36)
      ..cubicTo(
        size.width * 0.22,
        size.height * 0.08,
        size.width * 0.46,
        size.height * 0.88,
        size.width * 0.74,
        size.height * 0.42,
      )
      ..quadraticBezierTo(
        size.width * 0.88,
        size.height * 0.16,
        size.width,
        size.height * 0.14,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    final backPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFEE9336), Color(0xFFD06A18)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(backPath, backPaint);

    // Ola frontal más cálida/profunda
    final frontPath = Path()
      ..moveTo(0, size.height * 0.62)
      ..cubicTo(
        size.width * 0.25,
        size.height * 0.28,
        size.width * 0.52,
        size.height * 0.98,
        size.width * 0.80,
        size.height * 0.56,
      )
      ..quadraticBezierTo(
        size.width * 0.92,
        size.height * 0.38,
        size.width,
        size.height * 0.32,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    final frontPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFC55D14), Color(0xFF8C390A)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(frontPath, frontPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
