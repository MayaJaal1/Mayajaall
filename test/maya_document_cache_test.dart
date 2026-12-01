import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_document_cache.dart';

void main() {
  final uri = Uri.parse('https://7reels.cc/movie/1368337/watch');

  test('coalesced reads complete and a later refresh gets a new document', () async {
    final cache = MayaDocumentCache();
    final source = Completer<String>();
    var reads = 0;
    Future<String> read(Uri _) { reads++; return source.future; }
    final first = cache.load(uri, read), second = cache.load(uri, read);
    expect(identical(first, second), isTrue);
    expect(reads, 1);
    source.complete('public document');
    expect(await first.timeout(const Duration(seconds: 1)), 'public document');
    expect(await second, 'public document');
    expect(await cache.load(uri, (_) async { reads++; return 'updated document'; }), 'updated document');
    expect(reads, 2);
  });

  test('a failed read returns its error and leaves a retry available', () async {
    final cache = MayaDocumentCache();
    await expectLater(cache.load(uri, (_) => Future<String>.error(StateError('unavailable')))
        .timeout(const Duration(seconds: 1)), throwsStateError);
    expect(await cache.load(uri, (_) async => 'retry succeeded'), 'retry succeeded');
  });

  test('different episode queries never share their document result', () async {
    final cache = MayaDocumentCache();
    final first = Uri.parse('https://7reels.cc/tv/91239/watch?s=1&e=1');
    final next = Uri.parse('https://7reels.cc/tv/91239/watch?s=1&e=2');
    final pending = Completer<String>();
    final a = cache.load(first, (_) => pending.future);
    expect(await cache.load(next, (_) async => 'episode two'), 'episode two');
    pending.complete('episode one');
    expect(await a, 'episode one');
  });
}
