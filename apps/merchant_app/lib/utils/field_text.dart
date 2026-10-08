import 'package:flutter/widgets.dart';

/// Price as typed in an input: whole amounts without decimals (2500, not 2500.0).
String priceFieldText(double value) =>
    value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toString();

/// Selects the whole value so the first keystroke replaces prefilled text.
void selectAllText(TextEditingController controller) {
  controller.selection = TextSelection(baseOffset: 0, extentOffset: controller.text.length);
}
