/// A new ID such as `f1mjk2x9qa`. IDs are part of the printed QR code, and a
/// shorter text gives larger squares that a phone camera reads more easily.
String shortId(String prefix) => '$prefix${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
