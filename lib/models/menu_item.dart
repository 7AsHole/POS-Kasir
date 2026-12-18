class MenuItem {
  MenuItem(this.name, this.price, {this.active = true, this.description = ''});

  String name;
  int price;
  bool active;
  String description;
}
