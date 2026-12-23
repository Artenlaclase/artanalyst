import 'package:art_analyst_app/features/account/views/patron_session_boundary.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:art_analyst_shared/shared.dart';
import '../cubit/analysis_cubit.dart';
import '../cubit/analysis_state.dart';
import 'widgets/annotated_viewer.dart';
import 'widgets/mobile_analysis_pane.dart';
import 'package:art_analyst_app/core/widgets/smart_artwork_image.dart';
import 'widgets/panofsky_stepper.dart';
import 'widgets/worked_example_view.dart';
import 'widgets/artwork_introduction_card.dart';
import 'package:art_analyst_app/features/licensing/widgets/license_badge.dart';

class AnalysisView extends StatelessWidget {
  final String artworkId;
  final VoidCallback? onBack;

  const AnalysisView({super.key, required this.artworkId, this.onBack});

  @override
  Widget build(BuildContext context) {
    final compactHeader = MediaQuery.sizeOf(context).width < 900;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const ValueKey('analysis-back'),
          tooltip: 'Volver',
          icon: const Icon(Icons.arrow_back),
          onPressed: onBack ?? () => context.go('/catalog'),
        ),
        title: BlocBuilder<AnalysisCubit, AnalysisState>(
          builder: (context, state) {
            if (state is AnalysisLoaded && state.artwork.id == artworkId) {
              if (compactHeader) return const Text('Análisis', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold));
              return Text(
                state.artwork.title,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                overflow: TextOverflow.ellipsis,
              );
            }
            return const Text('Análisis Formal & Iconográfico');
          },
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.auto_stories_rounded),
            tooltip: 'Guía Metodológica y Explicación del Análisis',
            onPressed: () => context.push('/study'),
          ),
          BlocBuilder<AnalysisCubit, AnalysisState>(
            builder: (context, state) {
              if (state is AnalysisLoaded && state.artwork.id == artworkId) {
                final image = state.image;
                final semaphore = image?.semaphoreColor ?? LicenseSemaphore.red;
                final licenseType = image?.licenseType ?? LicenseType.copyright;
                return Padding(
                  padding: EdgeInsets.only(right: compactHeader ? 8 : 16),
                  child: Center(
                    child: LicenseBadge(
                      compact: compactHeader,
                      semaphore: semaphore,
                      licenseType: licenseType,
                      attributionText: image?.attributionText,
                      officialSourceUrl: state.artwork.officialUrl,
                      institutionName: state.artwork.source.toUpperCase(),
                    ),
                  ),
                );
              }
              return const SizedBox.shrink();
            },
          ),
          const PatronHeaderAction(),
        ],
      ),
      body: BlocBuilder<AnalysisCubit, AnalysisState>(
        builder: (context, state) {
          if (state is AnalysisLoading || state is AnalysisInitial) {
            return const Center(child: CircularProgressIndicator());
          }

          if (state is AnalysisError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, size: 48, color: Colors.red),
                  const SizedBox(height: 12),
                  Text(state.message),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: onBack ?? () => context.go('/catalog'),
                    child: const Text('Volver al catálogo'),
                  ),
                ],
              ),
            );
          }

          final loaded = state as AnalysisLoaded;
          // A previously mounted route must never expose a different work
          // from the shared Cubit (e.g. after browser history navigation).
          if (loaded.artwork.id != artworkId) {
            return Center(child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('Selecciona la obra nuevamente para continuar.',
                  textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FilledButton.tonal(
                  onPressed: onBack ?? () => context.go('/catalogo'),
                  child: const Text('Volver al catálogo'),
                ),
              ]),
            ));
          }

          return LayoutBuilder(
            builder: (context, constraints) {
              final isDesktopWeb = constraints.maxWidth >= 900;

              if (isDesktopWeb) {
                // Side-by-Side Dual Pane for Web / Desktop
                return Row(
                  children: [
                    // Left Pane: Interactive Visual Viewer (60% width)
                    Expanded(
                      flex: 6,
                      child: Container(
                        color: Colors.black.withOpacity(0.04),
                        child: AnnotatedViewer(
                          artwork: loaded.artwork,
                          image: loaded.image,
                          regions: loaded.regions,
                          onAddRegion: (r) => context.read<AnalysisCubit>().addRegion(r),
                          onDeleteRegion: (id) => context.read<AnalysisCubit>().deleteRegion(id),
                        ),
                      ),
                    ),

                    // Vertical Divider
                    const VerticalDivider(width: 1, thickness: 1),

                    // Right Pane: Panofsky Stepper & Guiding Questions (40% width)
                    Expanded(
                      flex: 4,
                      child: Container(
                        color: Theme.of(context).cardColor,
                        child: Column(
                          children: [
                            // Technical specs summary
                            Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          loaded.artwork.artistName ?? 'Artista desconocido',
                                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                                        ),
                                      ),
                                      InkWell(
                                        onTap: () => context.push('/study'),
                                        borderRadius: BorderRadius.circular(8),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF8B4513).withOpacity(0.08),
                                            borderRadius: BorderRadius.circular(8),
                                            border: Border.all(color: const Color(0xFF8B4513).withOpacity(0.25)),
                                          ),
                                          child: const Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(Icons.auto_stories_rounded, size: 14, color: Color(0xFF8B4513)),
                                              SizedBox(width: 4),
                                              Text(
                                                'Guía Panofsky',
                                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF8B4513)),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${loaded.artwork.dateDisplay ?? ''} • ${loaded.artwork.medium ?? ''}',
                                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                                  ),
                                  if (loaded.artwork.dimensions != null)
                                    Text(
                                      'Dimensiones: ${loaded.artwork.dimensions}',
                                      style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
                                    ),
                                ],
                              ),
                            ),
                            const Divider(height: 1),

                            // Stepper Content
                            Expanded(
                              child: SingleChildScrollView(
                                child: _buildGuide(context, loaded),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              } else {
                // Keep the artwork visible while the guide scrolls independently.
                final image = loaded.image;
                final canDisplay = image != null && image.canDisplayDirectly;
                return MobileAnalysisPane(
                  key: ValueKey(loaded.artwork.id),
                  canDisplay: canDisplay,
                  preview: image != null && image.canDisplayDirectly
                      ? SmartArtworkImage(
                          artworkId: loaded.artwork.id,
                          imageUrl: image.imageUrl,
                          fallbackUrl: image.thumbnailUrl,
                          fit: BoxFit.contain,
                          cacheWidth: 960,
                          placeholderTitle: loaded.artwork.title,
                          placeholderArtist: loaded.artwork.artistName,
                        )
                      : const Center(
                          child: Padding(
                            padding: EdgeInsets.all(8),
                            child: Text(
                              'Reproducción no disponible según sus permisos.',
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                  onExpand: () => _openMobileViewer(context),
                  guide: _buildGuide(context, loaded, showArtworkTitle: true),
                );
              }
            },
          );
        },
      ),
    );
  }

  Widget _buildGuide(BuildContext context, AnalysisLoaded loaded, {bool showArtworkTitle = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showArtworkTitle)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(loaded.artwork.title, key: const ValueKey('mobile-artwork-full-title'), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800), softWrap: true),
              const SizedBox(height: 4),
              Text([loaded.artwork.artistName, loaded.artwork.dateDisplay].whereType<String>().where((text) => text.isNotEmpty).join(' · '), style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        ArtworkIntroductionCard(artworkId: loaded.artwork.id),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: OutlinedButton.icon(
            icon: const Icon(Icons.auto_stories_outlined),
            label: const Text('Aprende con un ejemplo: Durero'),
            onPressed: () {
              FocusScope.of(context).unfocus();
              showDialog<void>(
                context: context,
                builder: (_) => const Dialog.fullscreen(
                  child: WorkedExampleView(),
                ),
              );
            },
          ),
        ),
        PanofskyStepper(
          guides: loaded.guides,
          initialProgress: loaded.userProgress,
          onSaveProgress: (lvl, resp, comp) {
            context.read<AnalysisCubit>().saveStepResponse(lvl, resp, comp);
          },
        ),
      ],
    );
  }

  void _openMobileViewer(BuildContext context) {
    final cubit = context.read<AnalysisCubit>();
    FocusScope.of(context).unfocus();
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(
              tooltip: 'Volver a las preguntas',
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(dialogContext).pop(),
            ),
            title: const Text('Visor de la obra'),
          ),
          body: SafeArea(
            child: BlocBuilder<AnalysisCubit, AnalysisState>(
              bloc: cubit,
              builder: (context, state) {
                if (state is! AnalysisLoaded) {
                  return const Center(child: Text('La obra no está disponible.'));
                }
                final viewer = AnnotatedViewer(
                  artwork: state.artwork,
                  image: state.image,
                  regions: state.regions,
                  onAddRegion: cubit.addRegion,
                  onDeleteRegion: cubit.deleteRegion,
                );
                // The existing copyright notice needs room for its full text.
                if (state.image?.canDisplayDirectly != true) {
                  return SingleChildScrollView(child: viewer);
                }
                return viewer;
              },
            ),
          ),
        ),
      ),
    );
  }

}
