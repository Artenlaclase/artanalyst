import 'package:art_analyst_app/data/repositories/artwork_repository.dart';
import 'package:art_analyst_shared/shared.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('La noche estrellada conserva su ID y reproduce un JPEG local PDM', () async {
    final repository = ArtworkRepository(enableRemoteBackend: false);
    const id = 'a1100000-0000-0000-0000-000000000011';
    final images = await repository.fetchPrimaryImages();
    final image = images[id]!;
    expect(image.artworkId, id);
    expect(image.imageUrl, 'assets/images/starry_night.jpg');
    expect(image.thumbnailUrl, image.imageUrl);
    expect(image.licenseType, LicenseType.publicDomainMark);
    expect(image.canDisplayDirectly, isTrue);
    expect(image.width, 1879);
    expect(image.height, 1500);
    final bytes = await rootBundle.load(image.imageUrl!);
    expect(bytes.lengthInBytes, 1262868);
    expect(bytes.getUint8(0), 0xff);
    expect(bytes.getUint8(1), 0xd8);
    final packageBytes = await rootBundle.load('packages/art_analyst_app/assets/images/starry_night.jpg');
    expect(packageBytes.lengthInBytes, bytes.lengthInBytes);
  });
}
