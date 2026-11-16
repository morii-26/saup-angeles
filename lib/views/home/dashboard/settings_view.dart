import 'package:flutter/material.dart';
import '../../../utils/app_colors.dart';

class SettingsView extends StatelessWidget {
  const SettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    return const _PlaceholderView(
      icon: Icons.settings_outlined,
      title: 'Settings',
      description: 'Configure user accounts, station info,\nintegrations, and system preferences.',
      badge: 'Coming soon',
    );
  }
}

class _PlaceholderView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final String? badge;

  const _PlaceholderView({
    required this.icon,
    required this.title,
    required this.description,
    this.badge,
  });

  @override
  Widget build(BuildContext context) {
    // Top-aligned with a little breathing room, never vertically centered.
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.only(top: 72),
        child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 68,
            height: 68,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.brandWith(0.08),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.brandWith(0.15)),
            ),
            child: Icon(icon, size: 32, color: AppColors.brand),
          ),
          const SizedBox(height: 20),
          if (badge != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.brandWith(0.08),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                badge!,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.brand,
                  letterSpacing: 0.4,
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Text(
            title,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: AppColors.text1,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            description,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.text2,
              height: 1.6,
            ),
          ),
        ],
      ),
      ),
    );
  }
}