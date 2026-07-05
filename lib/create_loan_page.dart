import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Formatter manual: sisipkan titik ribuan saat mengetik.
// Bekerja di digit mentah -> format ulang. Tidak butuh package.
class _ThousandsFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    // Ambil digit saja (buang titik lama & karakter non-angka).
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) {
      return const TextEditingValue(text: '');
    }

    // Sisipkan titik tiap 3 digit dari belakang.
    final buffer = StringBuffer();
    for (int i = 0; i < digits.length; i++) {
      if (i != 0 && (digits.length - i) % 3 == 0) buffer.write('.');
      buffer.write(digits[i]);
    }
    final formatted = buffer.toString();

    // Taruh kursor di akhir (cukup untuk input angka yang diketik urut).
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

class CreateLoanPage extends StatefulWidget {
  const CreateLoanPage({super.key});

  @override
  State<CreateLoanPage> createState() => _CreateLoanPageState();
}

class _CreateLoanPageState extends State<CreateLoanPage> {
  final _amountController = TextEditingController();
  final _termController = TextEditingController();
  final _itemController = TextEditingController();
  bool _isLoading = false;

  Future<void> _submit() async {
    // Buang titik ribuan SEBELUM parse (titik = desimal di Dart).
    final rawAmount = _amountController.text.replaceAll('.', '');
    final amount = double.tryParse(rawAmount);
    final term = int.tryParse(_termController.text);
    final item = _itemController.text.trim();

    if (amount == null || amount <= 0) {
      _showMessage('Jumlah pinjaman tidak valid');
      return;
    }
    if (term == null || term <= 0) {
      _showMessage('Tenor tidak valid');
      return;
    }

    setState(() => _isLoading = true);

    try {
      final userId = Supabase.instance.client.auth.currentUser!.id;

      await Supabase.instance.client.from('loans').insert({
        'borrower_id': userId,
        'amount': amount,
        'term_months': term,
        'item_description': item.isEmpty ? null : item,
        // interest_rate TIDAK dikirim -> masuk NULL.
        //   Pendana yang menentukan bunga saat funding.
        // status tidak dikirim -> otomatis 'pending' (default di database)
      });

      _showMessage('Pengajuan pinjaman berhasil');
      if (mounted) Navigator.pop(context); // balik ke dashboard
    } catch (e) {
      _showMessage('Gagal: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ajukan Pinjaman')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              children: [
                TextField(
                  controller: _amountController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [_ThousandsFormatter()],
                  decoration: const InputDecoration(
                    labelText: 'Jumlah pinjaman (Rp)',
                    hintText: 'contoh: 5.000.000',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _itemController,
                  decoration: const InputDecoration(
                    labelText: 'Keterangan barang/tujuan (opsional)',
                    hintText: 'contoh: iPhone 15',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _termController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Tenor (bulan)',
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _isLoading ? null : _submit,
                    child: const Text('Ajukan'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}