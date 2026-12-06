import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mayajaal/maya_catalog_data.dart';

String listing(int id, {String? next}) =>
    '<main><a href="/movie/$id"><img alt="Film $id" src="https://image.tmdb.org/$id.jpg"><h3>Film $id</h3></a></main>'
    '${next == null ? '' : '<a rel="next" href="$next">Next</a>'}';

void main() {
  test(
    'follows advertised nonconsecutive routes instead of guessing a page URL',
    () async {
      final catalog = MayaLinkedCatalog();
      final first = Uri.parse('https://nightflix.st/movies?sort=recent');
      final seen = <Uri>[];
      Future<String> read(Uri uri) async {
        seen.add(uri);
        return seen.length == 1
            ? listing(1, next: '/movies?sort=recent&cursor=next-token')
            : listing(2);
      }

      expect(
        (await catalog.read(
          first: first,
          page: 1,
          kind: MayaCatalogKind.movies,
          read: read,
        )).nextPage,
        2,
      );
      final second = await catalog.read(
        first: first,
        page: 2,
        kind: MayaCatalogKind.movies,
        read: read,
      );
      expect(second.items.single.uri.path, '/movie/2');
      expect(seen.last.queryParameters['cursor'], 'next-token');
      expect(second.nextPage, isNull);
      expect(
        (await catalog.read(
          first: first,
          page: 3,
          kind: MayaCatalogKind.movies,
          read: read,
        )).items,
        isEmpty,
      );
      expect(seen.length, 2);
    },
  );
  test(
    'external, insecure and repeated next routes never request another page',
    () async {
      for (final next in [
        'https://other.example/movies',
        'http://nightflix.st/movies',
        '/movies',
        'https://user:secret@nightflix.st/movies',
      ]) {
        final catalog = MayaLinkedCatalog();
        var reads = 0;
        final first = Uri.parse('https://nightflix.st/movies');
        final result = await catalog.read(
          first: first,
          page: 1,
          kind: MayaCatalogKind.movies,
          read: (_) async {
            reads++;
            return listing(1, next: next);
          },
        );
        expect(result.nextPage, isNull);
        await catalog.read(
          first: first,
          page: 2,
          kind: MayaCatalogKind.movies,
          read: (_) async {
            reads++;
            return listing(2);
          },
        );
        expect(reads, 1);
      }
    },
  );
  test(
    'federated load more includes rendered sources and follows their Next route',
    () async {
      final oldDoc = MayaCatalogRepository.renderDocument,
          oldCatalog = MayaCatalogRepository.renderCatalog;
      addTearDown(() {
        MayaCatalogRepository.renderDocument = oldDoc;
        MayaCatalogRepository.renderCatalog = oldCatalog;
      });
      MayaCatalogRepository.renderCatalog = null;
      final seen = <Uri>[];
      MayaCatalogRepository.renderDocument = (uri) async {
        if (uri.host != 'nightflix.st')
          throw const MayaCatalogException('Unavailable fixture');
        seen.add(uri);
        return uri.queryParameters['cursor'] == 'two'
            ? listing(2)
            : listing(1, next: '/movies?cursor=two');
      };
      final client = MockClient((_) async => http.Response('Unavailable', 503));
      addTearDown(client.close);
      final repo = MayaCatalogRepository(
        client: client,
        persist: false,
        includeAdditionalSources: true,
      );
      final first = await repo.watchPage(kind: MayaCatalogKind.movies).last;
      expect(first.items.single.uri.path, '/movie/1');
      expect(first.nextPage, 2);
      final second = await repo.page(kind: MayaCatalogKind.movies, page: 2);
      expect(second.items.single.uri.path, '/movie/2');
      expect(second.nextPage, isNull);
      expect(seen.last.queryParameters['cursor'], 'two');
    },
  );
}
