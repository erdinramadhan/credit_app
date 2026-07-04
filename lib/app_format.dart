/// Format angka jadi Rupiah dengan pemisah ribuan.
/// formatRupiah(15000000)   -> 'Rp 15.000.000'
/// formatRupiah('520000.0') -> 'Rp 520.000'
String formatRupiah(dynamic value) {
  final number = double.tryParse(value.toString()) ?? 0;
  final digits = number.round().toString(); // rupiah utuh, buang desimal

  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    // Sisipkan titik tiap kelipatan 3 digit dari belakang
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
    buffer.write(digits[i]);
  }
  return 'Rp $buffer';
}