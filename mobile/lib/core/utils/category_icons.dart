import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/material.dart';

/// Kategori simgeleri: veritabanında Material simge adı (ör. "bakery_dining") tutulur.
/// Yönetim panelinde bu listeden seçilir; uygulama adı simgeye çevirir.
/// (Flutter simgeleri derleme sırasında ağaçtan sarsıldığı için ad → simge eşlemesi sabit listedir.)
const kCategoryIcons = <String, IconData>{
  'shopping_cart': LucideIcons.shoppingCart,
  'local_grocery_store': LucideIcons.shoppingBasket,
  'set_meal': LucideIcons.fish,
  'egg': LucideIcons.egg,
  'bakery_dining': LucideIcons.croissant,
  'cake': LucideIcons.cake,
  'icecream': LucideIcons.iceCreamCone,
  'restaurant': LucideIcons.utensils,
  'local_cafe': LucideIcons.coffee,
  'local_pizza': LucideIcons.pizza,
  'lunch_dining': LucideIcons.sandwich,
  'checkroom': LucideIcons.shirt,
  'diamond': LucideIcons.gem,
  'devices': LucideIcons.monitorSmartphone,
  'phone_iphone': LucideIcons.smartphone,
  'computer': LucideIcons.laptop,
  'spa': LucideIcons.flower2,
  'content_cut': LucideIcons.scissors,
  'local_pharmacy': LucideIcons.pill,
  'chair': LucideIcons.armchair,
  'bed': LucideIcons.bed,
  'kitchen': LucideIcons.refrigerator,
  'handyman': LucideIcons.hammer,
  'build': LucideIcons.wrench,
  'car_repair': LucideIcons.car,
  'directions_car': LucideIcons.car,
  'local_gas_station': LucideIcons.fuel,
  'local_florist': LucideIcons.flower,
  'pets': LucideIcons.pawPrint,
  'child_friendly': LucideIcons.baby,
  'toys': LucideIcons.toyBrick,
  'sports_soccer': LucideIcons.trophy,
  'fitness_center': LucideIcons.dumbbell,
  'menu_book': LucideIcons.bookOpen,
  'school': LucideIcons.graduationCap,
  'medical_services': LucideIcons.stethoscope,
  'hotel': LucideIcons.hotel,
  'celebration': LucideIcons.partyPopper,
  'local_laundry_service': LucideIcons.washingMachine,
  'storefront': LucideIcons.store,
};

IconData iconForName(String? name) => kCategoryIcons[name] ?? LucideIcons.store;
