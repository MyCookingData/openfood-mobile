import 'package:flutter/material.dart';

IconData appParentCategoryIcon(String iconKey) {
  switch (iconKey.trim()) {
    case 'outdoor_grill':
      return Icons.outdoor_grill;
    case 'set_meal':
      return Icons.set_meal;
    case 'dinner_dining':
      return Icons.dinner_dining;
    case 'local_pizza':
      return Icons.local_pizza;
    case 'lunch_dining':
      return Icons.lunch_dining;
    case 'local_drink':
      return Icons.local_drink;
    case 'kebab_dining':
      return Icons.kebab_dining;
    case 'bakery_dining':
      return Icons.bakery_dining;
    case 'icecream':
      return Icons.icecream;
    case 'eco':
      return Icons.eco;
    case 'fastfood':
      return Icons.fastfood;
    case 'restaurant':
      return Icons.restaurant;
    case 'ramen_dining':
      return Icons.ramen_dining;
    case 'tapas':
      return Icons.tapas;
    case 'local_bar':
      return Icons.local_bar;
    case 'soup_kitchen':
      return Icons.soup_kitchen;
    case 'cake':
      return Icons.cake;
    case 'local_cafe':
      return Icons.local_cafe;
    default:
      return Icons.restaurant_menu;
  }
}
