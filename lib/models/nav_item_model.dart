import 'package:flutter/material.dart';

class NavItemModel {
  final IconData icon;
  final String label;
  final String pageTitle;
  final String pageSubtitle;

  const NavItemModel({
    required this.icon,
    required this.label,
    required this.pageTitle,
    required this.pageSubtitle,
  });
}