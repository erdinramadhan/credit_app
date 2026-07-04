import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'app_format.dart';

class LenderPortfolioPage extends StatefulWidget {
  const LenderPortfolioPage({super.key});

  @override
  State<LenderPortfolioPage> createState() => _LenderPortfolioPageState();
}

class _LenderPortfolioPageState extends State<LenderPortfolioPage> {
  late Future<List<Map<String, dynamic>>> _portfolioFuture;

  @override
  void initState() {
    super.initState();
    _portfolioFuture = _fetchPortfolio();
  }

  Future<List<Map<String, dynamic>>> _fetchPortfolio() {
    final myId = Supabase.instance.client.auth.currentUser!.id;

    // Pinjaman yang gua danai + nama peminjam + SEMUA cicilannya sekaligus
    return Supabase.instance.client
        .from('loans')
        .select('*, profiles!borrower_id(full_name), installments(*)')
        .eq('lender_id', myId)
        .order('created_at', ascending: false);
  }

  void _refresh() {
    setState(() {
      _portfolioFuture = _fetchPortfolio();
    });
  }

  Future<void> _viewProof(Map<String, dynamic> inst) async {
    try {
      final signedUrl = await Supabase.instance.client.storage
          .from('payment-proofs')
          .createSignedUrl(inst['proof_url'], 60);

      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (context) => Dialog(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 500),
              child: Image.network(signedUrl),
            ),
          ),
        ),
      );
    } catch (e) {
      _showMessage('Gagal membuka bukti: $e');
    }
  }

  Future<void> _confirm(Map<String, dynamic> inst) async {
    final supabase = Supabase.instance.client;

    try {
      final updated = await supabase
          .from('installments')
          .update({'paid_at': DateTime.now().toIso8601String()})
          .eq('id', inst['id'])
          .not('submitted_at', 'is', null)
          .isFilter('paid_at', null)
          .select();

      if (updated.isEmpty) {
        _showMessage('Cicilan ini sudah diproses.');
        _refresh();
        return;
      }

      await supabase.from('transactions').insert({
        'loan_id': inst['loan_id'],
        'type': 'repayment',
        'amount': inst['amount_due'],
      });

      final unpaid = await supabase
          .from('installments')
          .select('id')
          .eq('loan_id', inst['loan_id'])
          .isFilter('paid_at', null);

      final newStatus = unpaid.isEmpty ? 'completed' : 'repaying';
      await supabase
          .from('loans')
          .update({'status': newStatus})
          .eq('id', inst['loan_id']);

      _showMessage(unpaid.isEmpty
          ? 'Terkonfirmasi. Pinjaman lunas!'
          : 'Pembayaran terkonfirmasi.');
      _refresh();
    } catch (e) {
      _showMessage('Gagal: $e');
    }
  }

  Future<void> _reject(Map<String, dynamic> inst) async {
    try {
      final updated = await Supabase.instance.client
          .from('installments')
          .update({
            'proof_url': null,
            'submitted_at': null,
          })
          .eq('id', inst['id'])
          .isFilter('paid_at', null)
          .select();

      if (updated.isEmpty) {
        _showMessage('Cicilan ini sudah diproses.');
      } else {
        _showMessage('Bukti ditolak. Peminjam bisa mengajukan ulang.');
      }
      _refresh();
    } catch (e) {
      _showMessage('Gagal: $e');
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
      appBar: AppBar(title: const Text('Portofolio Saya')),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _portfolioFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('Gagal memuat: ${snapshot.error}'));
          }

          final loans = snapshot.data ?? [];

          if (loans.isEmpty) {
            return const Center(
              child: Text('Anda belum mendanai pinjaman apa pun.'),
            );
          }

          return ListView.builder(
            itemCount: loans.length,
            itemBuilder: (context, index) {
              final loan = loans[index];
              final borrowerName =
                  loan['profiles']?['full_name'] ?? 'Tanpa nama';

              // Urutkan cicilan per jatuh tempo (nested data tak dijamin urut)
              final installments =
                  List<Map<String, dynamic>>.from(loan['installments'] ?? [])
                    ..sort((a, b) =>
                        a['due_date'].toString().compareTo(b['due_date']));

              // Hitung yang menunggu konfirmasi, untuk penanda di judul
              final waitingCount = installments
                  .where((i) =>
                      i['paid_at'] == null && i['submitted_at'] != null)
                  .length;
              final item = loan['item_description'];
              final amountLabel = item == null || item.toString().isEmpty
                  ? formatRupiah(loan['amount'])
                  : '${formatRupiah(loan['amount'])} ($item)';

              return Card(
                margin:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: ExpansionTile(
                  title: Text(
                      '$borrowerName : ${loan['term_months']} bulan'),
                  subtitle: Text(
                      '$amountLabel • ${loan['status']}'),
                  trailing: waitingCount > 0
                      ? Badge(
                          label: Text('$waitingCount'),
                          backgroundColor: Colors.red,
                          child: const Icon(Icons.expand_more),
                        )
                      : const Icon(Icons.expand_more),
                  children: List.generate(installments.length, (i) {
                    final inst = installments[i];
                    final isPaid = inst['paid_at'] != null;
                    final isWaiting =
                        !isPaid && inst['submitted_at'] != null;

                    return ListTile(
                      dense: true,
                      leading: Icon(
                        isPaid
                            ? Icons.check_circle
                            : isWaiting
                                ? Icons.hourglass_top
                                : Icons.schedule,
                        color: isPaid
                            ? Colors.green
                            : isWaiting
                                ? Colors.orange
                                : null,
                      ),
                      title: Text('Bulan ${i + 1} — ${formatRupiah(inst['amount_due'])}'),
                      subtitle: Text('Jatuh tempo: ${inst['due_date']}'),
                      trailing: isPaid
                          ? const Text('LUNAS',
                              style: TextStyle(color: Colors.green))
                          : isWaiting
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.image),
                                      tooltip: 'Lihat bukti',
                                      onPressed: () => _viewProof(inst),
                                    ),
                                    OutlinedButton(
                                      onPressed: () => _reject(inst),
                                      child: const Text('Tolak'),
                                    ),
                                    const SizedBox(width: 4),
                                    FilledButton(
                                      onPressed: () => _confirm(inst),
                                      child: const Text('Konfirmasi'),
                                    ),
                                  ],
                                )
                              : const Text('BELUM'),
                    );
                  }),
                ),
              );
            },
          );
        },
      ),
    );
  }
}