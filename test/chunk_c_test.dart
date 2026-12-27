import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/deep_link.dart';
import 'package:mutual_aid_swap_app/core/listing_discovery.dart';
import 'package:mutual_aid_swap_app/core/lru_cache.dart';

void main() {
  group('deep link parsing', () {
    test('parses the canonical share link', () {
      expect(
        DeepLink.parseListingId(
            Uri.parse('https://elver.web.app/?listing=abc123')),
        'abc123',
      );
    });

    test('still parses legacy-host links (installed PWAs, old shares)', () {
      expect(
        DeepLink.parseListingId(Uri.parse(
            'https://paylas-yardimlasma.web.app/?listing=abc123')),
        'abc123',
      );
      expect(
        DeepLink.parseListingId(Uri.parse(
            'https://paylas-yardimlasma.firebaseapp.com/?listing=abc123')),
        'abc123',
      );
      expect(
        DeepLink.parseListingId(
            Uri.parse('https://elver.firebaseapp.com/?listing=abc123')),
        'abc123',
      );
    });

    test('rejects foreign hosts', () {
      expect(
        DeepLink.parseListingId(
            Uri.parse('https://evil.example/?listing=abc123')),
        isNull,
      );
      expect(
        DeepLink.parseCommunityId(
            Uri.parse('https://evil.example/?community=c1')),
        isNull,
      );
    });

    test('round-trips listingShareUrl, including encoded ids', () {
      expect(DeepLink.parseListingId(Uri.parse(listingShareUrl('a b&c'))),
          'a b&c');
    });

    test('parses hash-routed copies', () {
      expect(
        DeepLink.parseListingId(
            Uri.parse('https://paylas-yardimlasma.web.app/#/?listing=xyz')),
        'xyz',
      );
    });

    test('ignores missing, blank and absurd ids', () {
      expect(DeepLink.parseListingId(Uri.parse('https://x.app/')), isNull);
      expect(DeepLink.parseListingId(Uri.parse('https://x.app/?listing=')),
          isNull);
      expect(
          DeepLink.parseListingId(Uri.parse('https://x.app/?listing=%20%20')),
          isNull);
      expect(
          DeepLink.parseListingId(
              Uri.parse('https://x.app/?listing=${'a' * 201}')),
          isNull);
      expect(DeepLink.parseListingId(Uri.parse('file:///data/app')), isNull);
    });
  });

  group('LRU cache', () {
    test('evicts least recently used beyond entry cap', () {
      final cache = LruCache<String, int>(maxEntries: 2);
      cache.put('a', 1);
      cache.put('b', 2);
      expect(cache.get('a'), 1); // a now most recent
      cache.put('c', 3); // evicts b
      expect(cache.containsKey('b'), isFalse);
      expect(cache.get('a'), 1);
      expect(cache.get('c'), 3);
      expect(cache.length, 2);
    });

    test('evicts by total bytes and rejects oversized values', () {
      final cache = LruCache<String, List<int>>(
        maxEntries: 10,
        maxBytes: 10,
        sizeOf: (v) => v.length,
      );
      cache.put('a', List.filled(6, 0));
      cache.put('b', List.filled(6, 0)); // 12 > 10, evicts a
      expect(cache.containsKey('a'), isFalse);
      expect(cache.totalBytes, 6);
      cache.put('huge', List.filled(11, 0)); // never stored
      expect(cache.containsKey('huge'), isFalse);
      expect(cache.totalBytes, 6);
    });

    test('caches null values and updates existing keys', () {
      final cache =
          LruCache<String, int?>(maxEntries: 3, sizeOf: (v) => v ?? 0);
      cache.put('none', null);
      expect(cache.containsKey('none'), isTrue);
      expect(cache.get('none'), isNull);
      cache.put('x', 5);
      cache.put('x', 7);
      expect(cache.get('x'), 7);
      expect(cache.totalBytes, 7);
      cache.remove('x');
      expect(cache.totalBytes, 0);
    });
  });
}
