import 'package:flutter/material.dart';

class SnackbarHelper {
  static void showSuccess(
    BuildContext context,
    String message,
  ) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: Colors.green,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  /// Longer-lived and dismissible: for messages the person must not miss,
  /// like being signed out because the account was used elsewhere.
  static void showWarning(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 10),
  }) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: const Color(0xFFE65100),
          behavior: SnackBarBehavior.floating,
          duration: duration,
          showCloseIcon: true,
        ),
      );
  }

  static void showError(
    BuildContext context,
    String message,
  ) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }
}
