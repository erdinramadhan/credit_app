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

  // Hitung ulang status loan. Outstanding = belum lunas DAN belum dibebaskan.
  // Dipanggil dari _confirm DAN _waive (biar waive juga bisa menutup loan).
  Future<void> _recheckLoanStatus(dynamic loanId) async {
    final supabase = Supabase.instance.client;
    final outstanding = await supabase
        .from('installments')
        .select('id')
        .eq('loan_id', loanId)
        .isFilter('paid_at', null)
        .isFilter('waived_at', null);

    final newStatus = outstanding.isEmpty ? 'completed' : 'repaying';
    await supabase
        .from('loans')
        .update({'status': newStatus})
        .eq('id', loanId);
  }

  Color? _dueColor(Map<String, dynamic> inst) {
    if (inst['paid_at'] != null) return null;
    if (inst['waived_at'] != null) return null;
    final raw = inst['due_date'];
    if (raw == null) return null;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final due = DateTime.parse(raw.toString());
    final dueDate = DateTime(due.year, due.month, due.day);
    final selisih = dueDate.difference(today).inDays;

    if (selisih <= 0) return Colors.red;
    if (selisih <= 3) return Colors.orange;
    return null;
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

      // Status dihitung lewat fungsi bersama (memperhitungkan waived).
      await _recheckLoanStatus(inst['loan_id']);

      _showMessage('Pembayaran terkonfirmasi.');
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

  Future<void> _waive(Map<String, dynamic> inst) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapuskan cicilan ini?'),
        content: const Text(
            'Cicilan akan dibebaskan — peminjam tidak perlu membayarnya. '
            'Tindakan ini tidak bisa dibatalkan lewat aplikasi.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Hapuskan'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    try {
      final updated = await Supabase.instance.client
          .from('installments')
          .update({'waived_at': DateTime.now().toIso8601String()})
          .eq('id', inst['id'])
          .isFilter('paid_at', null)
          .isFilter('submitted_at', null)
          .select();

      if (updated.isEmpty) {
        _showMessage('Cicilan ini tidak bisa dihapuskan (sudah diproses).');
        _refresh();
        return;
      }

      // Waive juga bisa menutup loan kalau sisanya sudah lunas/dibebaskan.
      await _recheckLoanStatus(inst['loan_id']);
      _showMessage('Cicilan dihapuskan.');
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

  Icon _statusIcon(bool isWaived, bool isPaid, bool isWaiting) {
    if (isWaived) return const Icon(Icons.cancel, color: Colors.grey);
    return Icon(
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
    );
  }

  Widget _tempoLine(Map<String, dynamic> inst) {
    final dueColor = _dueColor(inst);
    return Row(
      children: [
        if (dueColor != null) ...[
          Icon(Icons.circle, size: 10, color: dueColor),
          const SizedBox(width: 6),
        ],
        Text(
          'Jatuh tempo: ${inst['due_date']}',
          style: TextStyle(
            fontSize: 12,
            color: dueColor ?? Colors.grey,
            fontWeight:
                dueColor == null ? FontWeight.normal : FontWeight.bold,
          ),
        ),
      ],
    );
  }

  Widget _installmentTile(Map<String, dynamic> inst, int i) {
    final isWaived = inst['waived_at'] != null;
    final isPaid = inst['paid_at'] != null;
    final isWaiting = !isPaid && !isWaived && inst['submitted_at'] != null;
    final judul = 'Bulan ${i + 1} — ${formatRupiah(inst['amount_due'])}';

    if (isWaiting) {
      return Padding(
        padding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _statusIcon(isWaived, isPaid, isWaiting),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(judul),
                      _tempoLine(inst),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 4,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.image, size: 18),
                  label: const Text('Bukti'),
                  onPressed: () => _viewProof(inst),
                ),
                OutlinedButton(
                  onPressed: () => _reject(inst),
                  child: const Text('Tolak'),
                ),
                FilledButton(
                  onPressed: () => _confirm(inst),
                  child: const Text('Konfirmasi'),
                ),
              ],
            ),
            const Divider(height: 16),
          ],
        ),
      );
    }

    Widget trailing;
    if (isWaived) {
      trailing =
          const Text('DIHAPUSKAN', style: TextStyle(color: Colors.grey));
    } else if (isPaid) {
      trailing =
          const Text('LUNAS', style: TextStyle(color: Colors.green));
    } else {
      trailing = OutlinedButton(
        onPressed: () => _waive(inst),
        child: const Text('Bebaskan'),
      );
    }

    return ListTile(
      dense: true,
      leading: _statusIcon(isWaived, isPaid, isWaiting),
      title: Text(judul),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _tempoLine(inst),
          if (isPaid && inst['paid_at'] != null)
            Text(
              'Dibayar: ${inst['paid_at'].toString().substring(0, 10)}',
              style: const TextStyle(fontSize: 12, color: Colors.green),
            ),
        ],
      ),
      trailing: trailing,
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

              final installments =
                  List<Map<String, dynamic>>.from(loan['installments'] ?? [])
                    ..sort((a, b) =>
                        a['due_date'].toString().compareTo(b['due_date']));

              final waitingCount = installments
                  .where((i) =>
                      i['paid_at'] == null &&
                      i['waived_at'] == null &&
                      i['submitted_at'] != null)
                  .length;

              bool adaMerah = false;
              bool adaOranye = false;
              for (final inst in installments) {
                final c = _dueColor(inst);
                if (c == Colors.red) adaMerah = true;
                if (c == Colors.orange) adaOranye = true;
              }
              final String? tempoWarning = adaMerah
                  ? '⚠ ada cicilan lewat tempo'
                  : adaOranye
                      ? '⚠ ada cicilan mendekati tempo'
                      : null;
              final Color tempoWarningColor =
                  adaMerah ? Colors.red : Colors.orange;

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
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('$amountLabel • ${loan['status']}'),
                      if (tempoWarning != null)
                        Text(
                          tempoWarning,
                          style: TextStyle(
                            color: tempoWarningColor,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                    ],
                  ),
                  trailing: waitingCount > 0
                      ? Badge(
                          label: Text('$waitingCount'),
                          backgroundColor: Colors.red,
                          child: const Icon(Icons.expand_more),
                        )
                      : const Icon(Icons.expand_more),
                  children: List.generate(
                    installments.length,
                    (i) => _installmentTile(installments[i], i),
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