import 'dart:async';

/// Recent decoder starts, counted by website rather than media CDN.
class MayaPlaybackSources {
  static final _updates = StreamController<void>.broadcast();
  static Map<String, int> _device = {};
  static Map<String, int> _network = {};

  static Stream<void> get changes => _updates.stream;
  static bool get hasNetworkTotals => _network.values.any((n) => n > 0);
  static Map<String, int> get totals =>
      Map.unmodifiable(hasNetworkTotals ? _network : _device);

  static void replaceTotals(Map<String, int> totals) {
    if (_sameCounts(_network, totals)) return;
    _network = Map.of(totals);
    _updates.add(null);
  }

  static void replaceDeviceTotals(Map<String, int> totals) {
    if (_sameCounts(_device, totals)) return;
    _device = Map.of(totals);
    _updates.add(null);
  }

  static bool _sameCounts(Map<String, int> a, Map<String, int> b) =>
      a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

  static Map<String, int> _countsFor(Iterable<String> hosts) =>
      hosts.any((host) => (_network[host] ?? 0) > 0) ? _network : _device;

  static List<String> preferred(Iterable<String> hosts) {
    final order = hosts.toSet().toList();
    final counts = _countsFor(order);
    final original = {for (var i = 0; i < order.length; i++) order[i]: i};
    order.sort((a, b) {
      final byStarts = (counts[b] ?? 0).compareTo(counts[a] ?? 0);
      return byStarts == 0 ? original[a]!.compareTo(original[b]!) : byStarts;
    });
    return order;
  }

  static String? primary(Iterable<String> hosts) {
    final order = preferred(hosts);
    if (order.isEmpty || (_countsFor(order)[order.first] ?? 0) <= 0)
      return null;
    return order.first;
  }
}
