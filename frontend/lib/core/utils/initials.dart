abstract final class Initials {
  static String fromName(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((part) => part.isNotEmpty);
    if (parts.isEmpty) {
      return '';
    }
    return parts.take(2).map((part) => part.substring(0, 1)).join().toUpperCase();
  }
}
