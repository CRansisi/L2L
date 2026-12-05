import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AppTextField extends StatelessWidget {
  const AppTextField({
    required this.controller,
    required this.label,
    this.keyboardType,
    this.validator,
    this.maxLength,
    this.onChanged,
    this.readOnly = false,
    this.prefix,
    this.prefixIcon,
    this.inputAction,
    this.autofocus = false,
    this.obscureText = false,
    this.inputFormatters,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final TextInputType? keyboardType;
  final String? Function(String?)? validator;
  final int? maxLength;
  final ValueChanged<String>? onChanged;
  final bool readOnly;
  final Widget? prefix;
  final Widget? prefixIcon;
  final TextInputAction? inputAction;
  final bool autofocus;
  final bool obscureText;
  final List<TextInputFormatter>? inputFormatters;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        prefix: prefix,
        prefixIcon: prefixIcon,
      ),
      keyboardType: keyboardType,
      validator: validator,
      maxLength: maxLength,
      onChanged: onChanged,
      readOnly: readOnly,
      textInputAction: inputAction,
      autofocus: autofocus,
      obscureText: obscureText,
      inputFormatters: inputFormatters,
    );
  }
}
