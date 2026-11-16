// lib/widgets/common/app_text_field.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '/utils/app_colors.dart';

/// A styled text field with a label above it, matching the dashboard's
/// inputs (white fill, light border, brand-colored focus ring).
/// Handles all border, focus, and error states in one place.
class AppTextField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final TextInputType? keyboardType;
  final TextCapitalization textCapitalization;
  final bool obscureText;
  final Widget? prefixIcon;
  final Widget? suffixIcon;

  /// Optional widget shown on the right side of the label row (e.g. "Forgot password?").
  final Widget? labelTrailing;

  final FocusNode? focusNode;
  final bool autofocus;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;

  /// Keystroke filters (length caps, no spaces...). See AppInputFormatters.
  final List<TextInputFormatter>? inputFormatters;

  /// Turns the keyboard's autocorrect / suggestions off (passwords, emails).
  final bool autocorrect;

  final void Function(String)? onChanged;

  /// Called when the user presses Enter / the keyboard's action key.
  final void Function(String)? onFieldSubmitted;
  final String? Function(String?)? validator;

  const AppTextField({
    super.key,
    required this.controller,
    required this.label,
    required this.hint,
    this.keyboardType,
    this.textCapitalization = TextCapitalization.none,
    this.obscureText = false,
    this.prefixIcon,
    this.suffixIcon,
    this.labelTrailing,
    this.focusNode,
    this.autofocus = false,
    this.textInputAction,
    this.autofillHints,
    this.inputFormatters,
    this.autocorrect = true,
    this.onChanged,
    this.onFieldSubmitted,
    this.validator,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildLabelRow(),
        const SizedBox(height: 8),
        _buildField(),
      ],
    );
  }

  Widget _buildLabelRow() {
    final labelWidget = Text(
      label,
      style: const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: AppColors.text1,
      ),
    );

    if (labelTrailing != null) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [labelWidget, labelTrailing!],
      );
    }
    return labelWidget;
  }

  OutlineInputBorder _border(Color color, [double width = 1]) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: color, width: width),
    );
  }

  Widget _buildField() {
    return TextFormField(
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      keyboardType: keyboardType,
      textCapitalization: textCapitalization,
      textInputAction: textInputAction,
      autofillHints: autofillHints,
      obscureText: obscureText,
      inputFormatters: inputFormatters,
      autocorrect: autocorrect,
      enableSuggestions: autocorrect,
      onChanged: onChanged,
      onFieldSubmitted: onFieldSubmitted,
      validator: validator,
      cursorColor: AppColors.brand,
      style: const TextStyle(
        fontSize: 14.5,
        color: AppColors.text1,
      ),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: AppColors.text3, fontSize: 14.5),
        prefixIcon: prefixIcon,
        suffixIcon: suffixIcon,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        filled: true,
        fillColor: Colors.white,
        enabledBorder: _border(AppColors.border),
        focusedBorder: _border(AppColors.brand, 1.5),
        errorBorder: _border(AppColors.error),
        focusedErrorBorder: _border(AppColors.error, 1.5),
        errorStyle: const TextStyle(fontSize: 11.5),
      ),
    );
  }
}