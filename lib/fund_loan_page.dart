import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'app_format.dart';

class FundLoanPage extends StatefulWidget {
  final Map<String, dynamic> loan;
  const FundLoanPage({super.key, required this.loan});

  @override
  State<FundLoanPage> createState() => _FundLoanPageState();
}

class _FundLoanPageState extends State<FundLoanPage> {
  final _interestController = TextEditingController();
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    // preview ikut update tiap bunga diketik
    _interestController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _interestController.dispose();
    super.dispose();
  }

  // Rumus flat — HARUS identik dengan _createInstallments biar preview = aktual.
  // return null kalau input belum valid (dipakai buat sembunyikan preview).
  Map<String, double>? _hitung() {
    final rate = double.tryParse(_interestController.text);
    if (rate == null || rate < 0) return null;

    final amount = double.parse(widget.loan['amount'].toString());
    final term = widget.loan['term_months'] as int;

    final totalInterest = amount * (rate / 100) * (term / 12);
    final totalPayable = amount + totalInterest;
    final monthly =
        double.parse((totalPayable / term).toStringAsFixed(2));

    return {
      'monthly': monthly,
      'totalPayable': totalPayable,
      'totalInterest': totalInterest,
    };
  }

  Future<void> _fund() async {
    final rate = double.tryParse(_interestController.text);
    if (rate == null || rate < 0) {
      _showMessage('Bunga tidak valid');
      return;
    }

    setState(() => _isLoading = true);
    final supabase = Supabase.instance.client;
    final lenderId = supabase.auth.currentUser!.id;
    final loan = widget.loan;

    try {
      // 1. Klaim + isi bunga sekaligus — HANYA jika masih pending & belum ada pendana.
      // .select() WAJIB: cek klaim benar-benar kena (anti race + anti RLS diam-diam).
      final updated = await supabase
          .from('loans')
          .update({
            'lender_id': lenderId,
            'status': 'funded',
            'interest_rate': rate,
          })
          .eq('id', loan['id'])
          .eq('status', 'pending')
          .isFilter('lender_id', null)
          .select();

      if (updated.isEmpty) {
        _showMessage('Pinjaman ini sudah didanai pendana lain.');
        if (mounted) Navigator.pop(context, true);
        return;
      }

      // 2. Catat uang bergerak.
      await supabase.from('transactions').insert({
        'loan_id': loan['id'],
        'type': 'funding',
        'amount': loan['amount'],
      });

      // 3. Generate cicilan — pakai `rate` dari input, BUKAN loan['interest_rate']
      //    (yang masih null saat pending).
      await _createInstallments(loan, rate);

      _showMessage('Pendanaan berhasil');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      _showMessage('Gagal: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _createInstallments(
      Map<String, dynamic> loan, double rate) async {
    final amount = double.parse(loan['amount'].toString());
    final term = loan['term_months'] as int;

    final totalInterest = amount * (rate / 100) * (term / 12);
    final totalPayable = amount + totalInterest;
    final monthly =
        double.parse((totalPayable / term).toStringAsFixed(2));

    final now = DateTime.now();
    final rows = List.generate(term, (i) {
      final dueDate = DateTime(now.year, now.month + i + 1, now.day);
      return {
        'loan_id': loan['id'],
        'due_date': dueDate.toIso8601String().substring(0, 10),
        'amount_due': monthly,
      };
    });

    await Supabase.instance.client.from('installments').insert(rows);
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loan = widget.loan;
    final borrowerName = loan['profiles']?['full_name'] ?? 'Tanpa nama';
    final item = loan['item_description'];
    final amountLabel = item == null || item.toString().isEmpty
        ? formatRupiah(loan['amount'])
        : '${formatRupiah(loan['amount'])} ($item)';
    final term = loan['term_months'];
    final hitung = _hitung();

    return Scaffold(
      appBar: AppBar(title: const Text('Danai Pinjaman')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(borrowerName,
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16)),
                        const SizedBox(height: 4),
                        Text('Jumlah: $amountLabel'),
                        Text('Tenor: $term bulan'),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: _interestController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Bunga (% per tahun)',
                    hintText: 'kamu yang tentukan',
                  ),
                ),
                const SizedBox(height: 20),
                // Live preview — hanya muncul kalau bunga valid.
                if (hitung != null)
                  Card(
                    color: Colors.blue.shade50,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Perkiraan (bunga flat):',
                              style:
                                  TextStyle(fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          Text(
                              'Cicilan/bulan: ${formatRupiah(hitung['monthly'])}'),
                          Text(
                              'Total bunga: ${formatRupiah(hitung['totalInterest'])}'),
                          Text(
                              'Total dibayar: ${formatRupiah(hitung['totalPayable'])}'),
                        ],
                      ),
                    ),
                  )
                else
                  const Text(
                    'Isi bunga untuk melihat perkiraan cicilan.',
                    style: TextStyle(color: Colors.grey),
                  ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: (_isLoading || hitung == null) ? null : _fund,
                  child: Text(_isLoading ? 'Memproses...' : 'Danai'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}