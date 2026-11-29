class Genre {
  final String genre;
  final String icon;
  final String text;
  bool active;
  final List<Genre> children;

  Genre({
    required this.genre,
    required this.icon,
    required this.text,
    required this.active,
    List<Genre>? children,
  }) : children = children ?? [];

  factory Genre.fromJson(Map<String, dynamic> json) {
    final rawChildren = json['children'];
    return Genre(
      genre: json['genre'] as String,
      icon: json['icon'] as String? ?? 'pop',
      text: json['text'] as String,
      active: json['active'] as bool? ?? false,
      children: rawChildren is List
          ? rawChildren
              .map((item) => Genre.fromJson(item as Map<String, dynamic>))
              .toList()
          : [],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'genre': genre,
      'icon': icon,
      'text': text,
      'active': active,
      if (children.isNotEmpty)
        'children': children.map((child) => child.toJson()).toList(),
    };
  }
}
