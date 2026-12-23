enum CategoryKind { income, expense }

final class Category {
  const Category({
    required this.id,
    required this.name,
    required this.kind,
    this.icon = 'other',
    this.color = 0xff4f46e5,
    this.archived = false,
  });
  final String id, name, icon;
  final int color;
  final CategoryKind kind;
  final bool archived;
}
