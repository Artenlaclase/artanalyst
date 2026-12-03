import 'package:flutter/material.dart';
import 'package:art_analyst_app/core/utils/url_helper.dart';

/// Logotipo oficial de ArtAnalyst / artenlaclase.cl.
/// Usa el archivo PNG transparente `assets/images/logo.png` (trazo blanco) y lo
/// tinta automáticamente según el tema activo:
/// - Modo Claro: Terracota (`#8B4513`)
/// - Modo Oscuro: Blanco puro (`Colors.white`)
class AppLogo extends StatelessWidget {
  final double size;
  final Color? color;

  const AppLogo({
    super.key,
    this.size = 36,
    this.color,
  });

  static const String _assetPath = 'assets/images/logo.png';

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tintColor = color ?? (isDark ? Colors.white : const Color(0xFF8B4513));

    return Image.asset(
      _assetPath,
      width: size,
      height: size,
      fit: BoxFit.contain,
      color: tintColor,
      colorBlendMode: BlendMode.srcIn,
      filterQuality: FilterQuality.medium,
      errorBuilder: (context, error, stackTrace) {
        return Image.asset(
          _assetPath,
          package: 'art_analyst_app',
          width: size,
          height: size,
          fit: BoxFit.contain,
          color: tintColor,
          colorBlendMode: BlendMode.srcIn,
          filterQuality: FilterQuality.medium,
          errorBuilder: (context2, error2, stackTrace2) {
            return Icon(
              Icons.palette_rounded,
              size: size * 0.8,
              color: tintColor,
            );
          },
        );
      },
    );
  }
}

/// Logotipo oficial de www.artenlaclase.cl (`assets/images/logo-artenlaclase.png`).
/// Se tinta automáticamente al color terracota en Modo Claro y blanco en Modo Oscuro
/// para mantener alto contraste en el panel de navegación.
class ArtenlaclaseLogo extends StatelessWidget {
  final double width;
  final Color? color;

  const ArtenlaclaseLogo({
    super.key,
    this.width = 78,
    this.color,
  });

  static const String _assetPath = 'assets/images/logo-artenlaclase.png';

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tintColor = color ?? (isDark ? Colors.white : const Color(0xFF8B4513));

    return Image.asset(
      _assetPath,
      width: width,
      fit: BoxFit.contain,
      color: tintColor,
      colorBlendMode: BlendMode.srcIn,
      filterQuality: FilterQuality.medium,
      errorBuilder: (context, error, stackTrace) {
        return Image.asset(
          _assetPath,
          package: 'art_analyst_app',
          width: width,
          fit: BoxFit.contain,
          color: tintColor,
          colorBlendMode: BlendMode.srcIn,
          filterQuality: FilterQuality.medium,
          errorBuilder: (context2, error2, stackTrace2) {
            return Image.network(
              _assetPath,
              width: width,
              fit: BoxFit.contain,
              color: tintColor,
              colorBlendMode: BlendMode.srcIn,
              filterQuality: FilterQuality.medium,
              errorBuilder: (context3, error3, stackTrace3) => const SizedBox.shrink(),
            );
          },
        );
      },
    );
  }
}

/// Botón clicable con el logotipo de www.artenlaclase.cl que abre el sitio web
/// en una nueva pestaña. Reutilizado en el `NavigationRail` (escritorio) y en
/// la cabecera `AppBar` (móvil).
class ArtenlaclaseLinkButton extends StatelessWidget {
  final double width;
  final EdgeInsetsGeometry padding;

  const ArtenlaclaseLinkButton({
    super.key,
    this.width = 76,
    this.padding = const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Visitar www.artenlaclase.cl',
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => openExternalUrl(
          context,
          'https://www.artenlaclase.cl',
          title: 'www.artenlaclase.cl',
        ),
        child: Padding(
          padding: padding,
          child: ArtenlaclaseLogo(width: width),
        ),
      ),
    );
  }
}
