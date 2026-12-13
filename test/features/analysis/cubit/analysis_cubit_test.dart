import 'package:art_analyst_app/data/repositories/artwork_repository.dart';
import 'package:art_analyst_app/features/analysis/cubit/analysis_cubit.dart';
import 'package:art_analyst_app/features/analysis/cubit/analysis_state.dart';
import 'package:art_analyst_shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AnalysisCubit — Estado inicial y carga determinista de análisis', () {
    late ArtworkRepository repository;
    late AnalysisCubit cubit;

    setUp(() {
      repository = ArtworkRepository(enableRemoteBackend: false);
      cubit = AnalysisCubit(
        repository: repository,
        userId: 'test-user-local',
      );
    });

    tearDown(() async {
      await cubit.close();
    });

    test('inicia en estado AnalysisInitial', () {
      expect(cubit.state, isA<AnalysisInitial>());
    });

    test('loadArtworkAnalysis carga estado inicial de obra local (Durero) con sus 3 niveles Panofsky', () async {
      final artworks = await repository.fetchArtworks();
      final images = await repository.fetchPrimaryImages();
      final durero = artworks.firstWhere((Artwork a) => a.id == 'sp01-durero-1500');
      final dureroImage = images[durero.id];

      await cubit.loadArtworkAnalysis(durero, dureroImage);

      expect(cubit.state, isA<AnalysisLoaded>());
      final loaded = cubit.state as AnalysisLoaded;

      expect(loaded.artwork.id, 'sp01-durero-1500');
      expect(loaded.currentLevel, PanofskyLevel.formal);
      expect(loaded.regions, isEmpty);
      expect(loaded.userProgress, isEmpty);
      expect(loaded.guides.length, 3);
      expect(
        loaded.guides.map((AnalysisGuide g) => g.level).toList(),
        const <PanofskyLevel>[
          PanofskyLevel.formal,
          PanofskyLevel.iconographic,
          PanofskyLevel.iconological,
        ],
      );
    });

    test('addRegion y deleteRegion actualizan las anotaciones en AnalysisLoaded', () async {
      final artworks = await repository.fetchArtworks();
      final durero = artworks.firstWhere((Artwork a) => a.id == 'sp01-durero-1500');
      await cubit.loadArtworkAnalysis(durero, null);

      final region = AnnotationRegion(
        id: 'roi-test-01',
        x: 0.42,
        y: 0.30,
        width: 0.16,
        height: 0.16,
        label: 'Mano derecha',
        notes: 'Gesto cristológico hacia el pecho.',
        category: 'symbol',
        createdAt: DateTime.utc(2026, 12, 13),
      );

      cubit.addRegion(region);
      var loaded = cubit.state as AnalysisLoaded;
      expect(loaded.regions.length, 1);
      expect(loaded.regions.first.label, 'Mano derecha');

      cubit.deleteRegion('roi-test-01');
      loaded = cubit.state as AnalysisLoaded;
      expect(loaded.regions, isEmpty);
    });
  });
}
