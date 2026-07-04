import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'app_format.dart';

class LenderConfirmationsPage extends StatefulWidget {
  const LenderConfirmationsPage({super.key});

  @override
  State<LenderConfirmationsPage> createState() =>
      _LenderConfirmationsPageState();
}

class _LenderConfirmationsPageState extends State<LenderConfirmationsPage> {
  late Future<List<Map<String, dynamic>>> _pendingProofsFuture;

  @override
  void initState() {
    super.initState();
    _pendingProofsFuture = _fetchPendingProofs();
  }

  Future<List<Map<String, dynamic>>> _fetchPendingProofs() {
    final myId = Supabase.instance.client.auth.currentUser!.id;

    // Cicilan MENUNGGU dari pinjaman yang GUA danai.
    // !inner = hanya cicilan yang loan induknya lolos filter di bawah.
    return Supabase.instance.client
        .from('installments')
        .select('*, loans!inner(*, profiles!borrower_id(full_name))')
        .eq('loans.lender_id', myId)
        .not('submitted_at', 'is', null)
        .isFilter('paid_at', null)
        .order('submitted_at', ascending: true); // paling lama nunggu di atas
  }

  void _refresh() {
    setState(() {
      _pendingProofsFuture = _fetchPendingProofs();
    });
  }

  Future<void> _viewProof(Map<String, dynamic> inst) async {
    try {
      // Bucket private: buat URL akses sementara (berlaku 60 detik)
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
      // 1. Tandai lunas — bersyarat: masih menunggu & belum lunas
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

      // 2. Catat uang bergerak
      await supabase.from('transactions').insert({
        'loan_id': inst['loan_id'],
        'type': 'repayment',
        'amount': inst['amount_due'],
      });

      // 3. Hitung ulang status loan dari fakta di database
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
      // Anulir bukti: cicilan balik ke keadaan "belum bayar"
      final updated = await Supabase.instance.client
          .from('installments')
          .update({
            'proof_url': null,
            'submitted_at': null,
          })
          .eq('id', inst['id'])
          .isFilter('paid_at', null) // yang sudah lunas tak bisa ditolak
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
      appBar: AppBar(title: const Text('Konfirmasi Pembayaran')),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _pendingProofsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('Gagal memuat: ${snapshot.error}'));
          }

          final items = snapshot.data ?? [];

          if (items.isEmpty) {
            return const Center(
              child: Text('Tidak ada pembayaran yang menunggu konfirmasi.'),
            );
          }

          return ListView.builder(
            itemCount: items.length,
            itemBuilder: (context, index) {
              final inst = items[index];
              final borrowerName =
                  inst['loans']?['profiles']?['full_name'] ?? 'Tanpa nama';

              return Card(
                margin:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('$borrowerName — ${formatRupiah(inst['amount_due'])}',
                          style: Theme.of(context).textTheme.titleMedium),
                      Text('Jatuh tempo: ${inst['due_date']}'),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          TextButton.icon(
                            icon: const Icon(Icons.image),
                            label: const Text('Lihat bukti'),
                            onPressed: () => _viewProof(inst),
                          ),
                          const Spacer(),
                          OutlinedButton(
                            onPressed: () => _reject(inst),
                            child: const Text('Tolak'),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: () => _confirm(inst),
                            child: const Text('Konfirmasi'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}