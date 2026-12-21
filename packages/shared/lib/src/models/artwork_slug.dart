/// Public aliases for the curated 35 records. These values are stable, not
/// recomputed from titles; all internal identifiers remain unchanged.
const curatedArtworkSlugs = <String, String>{
  'a1000000-0000-0000-0000-000000000001': 'autorretrato-con-sombrero-de-paja-van-gogh',
  'a2000000-0000-0000-0000-000000000002': 'nenufares-claude-monet',
  'a3000000-0000-0000-0000-000000000003': 'la-joven-de-la-perla-vermeer',
  'a4000000-0000-0000-0000-000000000004': 'mona-lisa-leonardo-da-vinci',
  'a5000000-0000-0000-0000-000000000005': 'el-caminante-sobre-el-mar-de-nubes-friedrich',
  'a6000000-0000-0000-0000-000000000006': 'autorretrato-con-boina-y-cuello-alzado-rembrandt',
  'a7000000-0000-0000-0000-000000000007': 'el-3-de-mayo-en-madrid-goya',
  'a8000000-0000-0000-0000-000000000008': 'el-nacimiento-de-venus-botticelli',
  'a9000000-0000-0000-0000-000000000009': 'la-clase-de-danza-degas',
  'a1000000-0000-0000-0000-000000000010': 'los-jugadores-de-cartas-cezanne',
  'a1100000-0000-0000-0000-000000000011': 'la-noche-estrellada-van-gogh',
  'a1200000-0000-0000-0000-000000000012': 'impresion-sol-naciente-monet',
  'a1300000-0000-0000-0000-000000000013': 'la-gran-ola-hokusai',
  'a1400000-0000-0000-0000-000000000014': 'el-grito-munch',
  'a1500000-0000-0000-0000-000000000015': 'el-beso-klimt',
  'sp01-durero-1500': 'autorretrato-durero-1500',
  'sp02-parmigianino-1524': 'autorretrato-en-un-espejo-convexo-parmigianino',
  'sp03-sofonisba-1556': 'autorretrato-con-caballete-sofonisba',
  'sp04-leonardo-1512': 'autorretrato-a-la-sanguina-leonardo',
  'sp05-tiziano-1567': 'autorretrato-tiziano',
  'sp06-rubens-1609': 'autorretrato-con-su-esposa-rubens',
  'sp07-leyster-1630': 'autorretrato-sonriente-leyster',
  'sp08-artemisia-1638': 'autorretrato-como-alegoria-de-la-pintura-gentileschi',
  'sp09-velazquez-1656': 'las-meninas-velazquez',
  'sp10-rembrandt-1665': 'autorretrato-con-dos-circulos-rembrandt',
  'sp11-vigeelbrun-1782': 'autorretrato-con-sombrero-de-paja-vigee-le-brun',
  'sp12-goya-1795': 'autorretrato-en-el-estudio-goya',
  'sp13-courbet-1843': 'el-desesperado-courbet',
  'sp14-friedrich-1810': 'autorretrato-friedrich',
  'sp15-cezanne-1875': 'autorretrato-con-fondo-rosa-cezanne',
  'sp16-cassatt-1878': 'autorretrato-cassatt',
  'sp17-monet-1886': 'autorretrato-con-boina-monet',
  'sp18-vangogh-1889': 'autorretrato-con-oreja-vendada-van-gogh',
  'sp19-gauguin-1893': 'autorretrato-con-paleta-gauguin',
  'sp20-schiele-1910': 'autorretrato-con-manos-en-el-pecho-schiele',
};

bool validCuratedSlug(String value) =>
    RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$').hasMatch(value);

String humanSlug(String value) {
  var result = value.toLowerCase();
  const groups = {
    'áàäâãå': 'a', 'éèëê': 'e', 'íìïî': 'i', 'óòöôõ': 'o',
    'úùüû': 'u', 'ñ': 'n', 'ç': 'c',
  };
  for (final group in groups.entries) {
    for (final c in group.key.split('')) {
      result = result.replaceAll(c, group.value);
    }
  }
  result = result.replaceAll(RegExp(r'[\u0300-\u036f]'), '')
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  // Avoid unbounded URLs from externally supplied titles.
  if (result.length > 100) {
    result = result.substring(0, 100).replaceAll(RegExp(r'-+$'), '');
  }
  return result.isEmpty ? 'obra' : result;
}

String? wikimediaPageIdFromRoute(String value) {
  final old = RegExp(r'^live-wiki-([1-9][0-9]{0,14})$').firstMatch(value);
  if (old != null) return old.group(1);
  final modern = RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*--wiki-([1-9][0-9]{0,14})$').firstMatch(value);
  return modern?.group(1);
}
