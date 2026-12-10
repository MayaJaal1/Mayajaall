/// Recent decoder starts, counted by website rather than media CDN.
class MayaPlaybackSources {
  static final _device = <String, int>{};
  static Map<String, int> _network = {};

  static bool get hasNetworkTotals => _network.isNotEmpty;
  static Map<String, int> get totals =>
      Map.unmodifiable(hasNetworkTotals ? _network : _device);

  static void replaceTotals(Map<String, int> totals) {
    _network = Map.of(totals);
  }

  static void record(String host) =>
      _device.update(host, (n) => n + 1, ifAbsent: () => 1);

  static List<String> preferred(Iterable<String> hosts) {
    final counts = hasNetworkTotals ? _network : _device;
    final order = hosts.toSet().toList();
    final original = {for (var i = 0; i < order.length; i++) order[i]: i};
    order.sort((a, b) {
      final byStarts = (counts[b] ?? 0).compareTo(counts[a] ?? 0);
      return byStarts == 0 ? original[a]!.compareTo(original[b]!) : byStarts;
    });
    return order;
  }

  static String? primary(Iterable<String> hosts) {
    final order = preferred(hosts);
    if (order.isEmpty || (totals[order.first] ?? 0) == 0) return null;
    return order.first;
  }
}
