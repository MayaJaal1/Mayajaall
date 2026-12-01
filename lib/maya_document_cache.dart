import 'dart:async';

/// Share only an in-flight public document read. Success and failure both
/// release the entry, allowing later refreshes and retries.
class MayaDocumentCache {
  final _pending = <String, Future<String>>{};

  Future<String> load(Uri uri, Future<String> Function(Uri) read) {
    final key = uri.toString();
    return _pending.putIfAbsent(key, () => Future<String>.sync(() => read(uri))
        .whenComplete(() {
          // Map.remove returns the cached Future. Returning that value here
          // would make whenComplete await its own result forever.
          _pending.remove(key);
        }));
  }
}
