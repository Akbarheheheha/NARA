import 'package:apk_musik/shared/widgets/artwork_tile.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('upgradeArtworkUrl upgrades YouTube Music and Deezer low-res URLs', () {
    expect(
      upgradeArtworkUrl(
        'https://yt3.googleusercontent.com/abc=w120-h120-l90-rj',
      ),
      'https://yt3.googleusercontent.com/abc=w800-h800-l90-rj',
    );
    expect(
      upgradeArtworkUrl(
        'https://lh3.googleusercontent.com/xyz=s120-c-k-c0x00ffffff-no-rj',
      ),
      'https://lh3.googleusercontent.com/xyz=s800-c-k-c0x00ffffff-no-rj',
    );
    expect(
      upgradeArtworkUrl(
        'https://cdn-images.dzcdn.net/images/cover/hash/500x500-000000-80-0-0.jpg',
      ),
      'https://cdn-images.dzcdn.net/images/cover/hash/1000x1000-000000-80-0-0.jpg',
    );
    expect(
      upgradeArtworkUrl('https://example.com/cover.jpg'),
      'https://example.com/cover.jpg',
    );
    expect(upgradeArtworkUrl(null), isNull);
  });
}
