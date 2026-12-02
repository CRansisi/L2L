class Contact {
  const Contact({
    required this.id,
    required this.name,
    this.photoPath,
  });

  final String id;
  final String name;
  final String? photoPath;
}
