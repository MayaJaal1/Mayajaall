/// Validator for resuming an interrupted, identity-encoded HTTPS file.
class MayaDownloadResume {
  static bool strongEtag(String value) =>
      value.length >= 2 && value.length <= 512 && value.startsWith('"') &&
      value.endsWith('"') && !value.contains(RegExp(r'[\r\n\x00]'));

  static bool validRange(String? range, int offset, int total, int length) {
    final match = RegExp(r'^bytes (\d+)-(\d+)/(\d+)$').firstMatch(range ?? '');
    if (match == null || offset <= 0 || total <= offset) return false;
    return int.tryParse(match[1]!) == offset &&
        int.tryParse(match[2]!) == total - 1 &&
        int.tryParse(match[3]!) == total &&
        length == total - offset;
  }
}
