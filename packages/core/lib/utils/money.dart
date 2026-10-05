import 'package:intl/intl.dart';

String formatNaira(num amount, {bool showDecimals = false}) {
  final formatter = NumberFormat.currency(
    symbol: '₦',
    decimalDigits: showDecimals ? 2 : 0,
  );
  return formatter.format(amount);
}
