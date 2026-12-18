class MenuItem {
  MenuItem(
    this.name,
    this.price, {
    this.id,
    this.active = true,
    this.description = '',
    this.imageUrl = '',
  });

  factory MenuItem.fromMap(Map<String, dynamic> map) => MenuItem(
    map['nama'] as String? ?? '',
    (map['harga'] as num?)?.toInt() ?? 0,
    id: (map['id'] as num?)?.toInt(),
    active: map['is_active'] as bool? ?? true,
    description: map['deskripsi'] as String? ?? '',
    imageUrl: map['gambar_url'] as String? ?? '',
  );

  int? id;
  String name;
  int price;
  bool active;
  String description;
  String imageUrl;
}
