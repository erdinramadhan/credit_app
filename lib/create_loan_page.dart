import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class CreateLoanPage extends StatefulWidget {
  const CreateLoanPage({super.key});

  @override
  State<CreateLoanPage> createState() => _CreateLoanPageState();
}

class _CreateLoanPageState extends State<CreateLoanPage> {
  final _amountController = TextEditingController();
  final _interestController = TextEditingController();
  final _termController = TextEditingController();
  final _itemController = TextEditingController();
  bool _isLoading = false;

  Future<void> _submit() async {
    // Validasi input SEBELUM dikirim ke server
    final amount = double.tryParse(_amountController.text);
    final interest = double.tryParse(_interestController.text);
    final term = int.tryParse(_termController.text);
    final item = _itemController.text.trim(); // ini yang kemarin hilang

    if (amount == null || amount <= 0) {
      _showMessage('Jumlah pinjaman tidak valid');
      return;
    }
    if (interest == null || interest < 0) {
      _showMessage('Bunga tidak valid');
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
        'interest_rate': interest,
        'term_months': term,
        'item_description': item.isEmpty ? null : item,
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
                  decoration: const InputDecoration(
                    labelText: 'Jumlah pinjaman (Rp)',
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
                  controller: _interestController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Bunga (% per tahun)',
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