import 'package:flutter/material.dart';

/// Un widget inteligente y de alto rendimiento para renderizar obras de arte.
/// Prioriza imágenes empaquetadas localmente (0 ms de latencia) para garantizar
/// una carga instantánea y sin bloqueos de red o políticas de Wikimedia,
/// con respaldo automático a URLs remotas y placeholders estéticos de carga.
class SmartArtworkImage extends StatelessWidget {
  final String? artworkId;
  final String? imageUrl;
  final String? fallbackUrl;
  final BoxFit fit;
  final int? cacheWidth;
  final String? placeholderTitle;
  final String? placeholderArtist;
  final double? width;
  final double? height;

  /// Callback opcional que notifica la relación de aspecto real (`width / height`)
  /// una vez decodificada la imagen (horizontal, vertical o cuadrada).
  final ValueChanged<double>? onAspectRatioResolved;

  const SmartArtworkImage({
    super.key,
    this.artworkId,
    this.imageUrl,
    this.fallbackUrl,
    this.fit = BoxFit.cover,
    this.cacheWidth,
    this.placeholderTitle,
    this.placeholderArtist,
    this.width,
    this.height,
    this.onAspectRatioResolved,
  });

  /// Mapeo de identificadores de obra a activos locales de alta fidelidad empaquetados.
  static const Map<String, String> localAssets = {
    'a1000000-0000-0000-0000-000000000001': 'assets/images/van_gogh.jpg',
    'a2000000-0000-0000-0000-000000000002': 'assets/images/monet.jpg',
    'a3000000-0000-0000-0000-000000000003': 'assets/images/vermeer.jpg',
    'a5000000-0000-0000-0000-000000000005': 'assets/images/friedrich.jpg',
  };

  ImageProvider _assetProvider(String path, {String? package}) {
    return ResizeImage.resizeIfNeeded(
      cacheWidth,
      null,
      AssetImage(path, package: package),
    );
  }

  ImageProvider _networkProvider(String url) {
    return ResizeImage.resizeIfNeeded(
      cacheWidth,
      null,
      NetworkImage(url),
    );
  }

  Widget _buildImage({
    required ImageProvider provider,
    ImageLoadingBuilder? loadingBuilder,
    ImageErrorWidgetBuilder? errorBuilder,
  }) {
    if (onAspectRatioResolved == null) {
      return Image(
        image: provider,
        fit: fit,
        width: width,
        height: height,
        loadingBuilder: loadingBuilder,
        errorBuilder: errorBuilder,
      );
    }

    return _TrackedImage(
      imageProvider: provider,
      fit: fit,
      width: width,
      height: height,
      loadingBuilder: loadingBuilder,
      errorBuilder: errorBuilder,
      onAspectRatioResolved: onAspectRatioResolved!,
    );
  }

  @override
  Widget build(BuildContext context) {
    // 1. Verificar si existe un activo local pre-cargado para este ID de obra
    final localAsset = artworkId != null ? localAssets[artworkId] : null;

    if (localAsset != null) {
      return _buildImage(
        provider: _assetProvider(localAsset),
        errorBuilder: (context, error, stackTrace) {
          // Intentar con la clave de paquete si se ejecuta desde monorepo
          return _buildImage(
            provider: _assetProvider(localAsset, package: 'art_analyst_app'),
            errorBuilder: (context2, error2, stackTrace2) {
              return _buildFromUrl(context, imageUrl);
            },
          );
        },
      );
    }

    return _buildFromUrl(context, imageUrl);
  }

  Widget _buildFromUrl(BuildContext context, String? url) {
    if (url == null || url.isEmpty) {
      return _buildFallback(context);
    }

    if (url.startsWith('assets/')) {
      return _buildImage(
        provider: _assetProvider(url),
        errorBuilder: (context, error, stackTrace) {
          return _buildImage(
            provider: _assetProvider(url, package: 'art_analyst_app'),
            errorBuilder: (context2, error2, stackTrace2) => _buildFallback(context),
          );
        },
      );
    }

    return _buildNetworkImage(context, url, fallbackUrl);
  }

  Widget _buildNetworkImage(BuildContext context, String url, String? secondaryUrl) {
    return _buildImage(
      provider: _networkProvider(url),
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return Container(
          color: const Color(0xFF2E2421),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Theme.of(context).colorScheme.primary,
                    value: progress.expectedTotalBytes != null
                        ? progress.cumulativeBytesLoaded / progress.expectedTotalBytes!
                        : null,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  progress.expectedTotalBytes != null
                      ? '${((progress.cumulativeBytesLoaded / progress.expectedTotalBytes!) * 100).toInt()}%'
                      : 'Cargando...',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        );
      },
      errorBuilder: (context, error, stackTrace) {
        if (secondaryUrl != null && secondaryUrl.isNotEmpty && secondaryUrl != url) {
          return _buildNetworkImage(context, secondaryUrl, null);
        }
        return _buildFallback(context);
      },
    );
  }

  Widget _buildFallback(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFF5D4037).withOpacity(0.9),
            const Color(0xFF2E1C14),
          ],
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.palette_rounded, size: 36, color: Colors.amberAccent),
            if (placeholderTitle != null) ...[
              const SizedBox(height: 8),
              Text(
                placeholderTitle!,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ],
            if (placeholderArtist != null) ...[
              const SizedBox(height: 4),
              Text(
                placeholderArtist!,
                textAlign: TextAlign.center,
                maxLines: 1,
                style: const TextStyle(color: Colors.white70, fontSize: 10),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Widget interno que escucha el [ImageStream] del [ImageProvider] compartido
/// (sin duplicar descargas gracias a la caché de Flutter) para reportar la
/// relación de aspecto real (`width / height`) de la imagen decodificada.
class _TrackedImage extends StatefulWidget {
  final ImageProvider imageProvider;
  final BoxFit fit;
  final double? width;
  final double? height;
  final ImageLoadingBuilder? loadingBuilder;
  final ImageErrorWidgetBuilder? errorBuilder;
  final ValueChanged<double> onAspectRatioResolved;

  const _TrackedImage({
    required this.imageProvider,
    required this.fit,
    this.width,
    this.height,
    this.loadingBuilder,
    this.errorBuilder,
    required this.onAspectRatioResolved,
  });

  @override
  State<_TrackedImage> createState() => _TrackedImageState();
}

class _TrackedImageState extends State<_TrackedImage> {
  ImageStream? _imageStream;
  ImageStreamListener? _listener;
  double? _lastReportedRatio;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolveImage();
  }

  @override
  void didUpdateWidget(covariant _TrackedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.imageProvider != oldWidget.imageProvider) {
      _lastReportedRatio = null;
      _resolveImage();
    }
  }

  void _resolveImage() {
    final newStream = widget.imageProvider.resolve(createLocalImageConfiguration(context));
    if (newStream.key == _imageStream?.key) return;

    _stopListening();
    _imageStream = newStream;
    _listener = ImageStreamListener(
      (ImageInfo info, bool synchronousCall) {
        final w = info.image.width;
        final h = info.image.height;
        if (w > 0 && h > 0) {
          final ratio = w / h;
          if (_lastReportedRatio == null || (_lastReportedRatio! - ratio).abs() > 0.002) {
            _lastReportedRatio = ratio;
            if (synchronousCall) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) widget.onAspectRatioResolved(ratio);
              });
            } else if (mounted) {
              widget.onAspectRatioResolved(ratio);
            }
          }
        }
      },
      onError: (Object exception, StackTrace? stackTrace) {
        // El error visual se maneja en el errorBuilder del widget Image.
      },
    );
    _imageStream!.addListener(_listener!);
  }

  void _stopListening() {
    if (_imageStream != null && _listener != null) {
      _imageStream!.removeListener(_listener!);
    }
    _imageStream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _stopListening();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Image(
      image: widget.imageProvider,
      fit: widget.fit,
      width: widget.width,
      height: widget.height,
      loadingBuilder: widget.loadingBuilder,
      errorBuilder: widget.errorBuilder,
    );
  }
}
