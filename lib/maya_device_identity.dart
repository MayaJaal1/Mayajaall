class MayaDeviceIdentity {
  /// Android's app/signing-key scoped identifier, not the OS build/model ID.
  static String? android(String? raw) {
    final value = raw?.trim().toLowerCase() ?? '';
    if (!RegExp(r'^[a-f0-9]{16}$').hasMatch(value) ||
        value == '0000000000000000' ||
        value == '9774d56d682e549c')
      return null;
    return 'and-$value';
  }
}
