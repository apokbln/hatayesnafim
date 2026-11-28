import 'package:flutter/material.dart';

/// Kategori simgeleri: veritabanında Material simge adı (ör. "bakery_dining") tutulur.
/// Yönetim panelinde bu listeden seçilir; uygulama adı simgeye çevirir.
/// (Flutter simgeleri derleme sırasında ağaçtan sarsıldığı için ad → simge eşlemesi sabit listedir.)
const kCategoryIcons = <String, IconData>{
  'shopping_cart': Icons.shopping_cart_outlined,
  'local_grocery_store': Icons.local_grocery_store_outlined,
  'set_meal': Icons.set_meal_outlined,
  'egg': Icons.egg_outlined,
  'bakery_dining': Icons.bakery_dining_outlined,
  'cake': Icons.cake_outlined,
  'icecream': Icons.icecream_outlined,
  'restaurant': Icons.restaurant_outlined,
  'local_cafe': Icons.local_cafe_outlined,
  'local_pizza': Icons.local_pizza_outlined,
  'lunch_dining': Icons.lunch_dining_outlined,
  'checkroom': Icons.checkroom_outlined,
  'diamond': Icons.diamond_outlined,
  'devices': Icons.devices_outlined,
  'phone_iphone': Icons.phone_iphone_outlined,
  'computer': Icons.computer_outlined,
  'spa': Icons.spa_outlined,
  'content_cut': Icons.content_cut,
  'local_pharmacy': Icons.local_pharmacy_outlined,
  'chair': Icons.chair_outlined,
  'bed': Icons.bed_outlined,
  'kitchen': Icons.kitchen_outlined,
  'handyman': Icons.handyman_outlined,
  'build': Icons.build_outlined,
  'car_repair': Icons.car_repair_outlined,
  'directions_car': Icons.directions_car_outlined,
  'local_gas_station': Icons.local_gas_station_outlined,
  'local_florist': Icons.local_florist_outlined,
  'pets': Icons.pets_outlined,
  'child_friendly': Icons.child_friendly_outlined,
  'toys': Icons.toys_outlined,
  'sports_soccer': Icons.sports_soccer_outlined,
  'fitness_center': Icons.fitness_center_outlined,
  'menu_book': Icons.menu_book_outlined,
  'school': Icons.school_outlined,
  'medical_services': Icons.medical_services_outlined,
  'hotel': Icons.hotel_outlined,
  'celebration': Icons.celebration_outlined,
  'local_laundry_service': Icons.local_laundry_service_outlined,
  'storefront': Icons.storefront_outlined,
};

IconData iconForName(String? name) => kCategoryIcons[name] ?? Icons.storefront_outlined;
