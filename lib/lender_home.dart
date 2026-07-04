import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'lender_portfolio_page.dart';
import 'lender_confirmations_page.dart';
import 'app_format.dart';
import 'change_password_page.dart';

class LenderHome extends StatefulWidget {
  const LenderHome({super.key});

  @override
  State<LenderHome> createState() => _LenderHomeState();
}

class _LenderHomeState extends State<LenderHome> {
  late Future<List<Map<String, dynamic>>> _loansFuture;
  int _waitingCount = 0;

  @override
  void initState() {
    super.initState();
    _loansFuture = _fetchPendingLoans();
    _countWaiting();
  }

  Future<List<Map<String, dynamic>>> _fetchPendingLoans() {
    return Supabase.instance.client
        .from('loans')
        .select('*, profiles!borrower_id(full_name)')
        .eq('status', 'pending')
        .order('created_at', ascending: false);
  }

  // Hitung cicilan MENUNGGU di pinjaman yang gua danai (untuk badge)
  Future<void> _countWaiting() async {
    final myId = Supabase.instance.client.auth.currentUser!.id;

    final rows = await Supabase.instance.client
        .from('installments')
        .select('id, loans!inner(lender_id)')
        .eq('loans.lender_id', myId)
        .not('submitted_at', 'is', null)
        .isFilter('paid_at', null);

    if (mounted) setState(() => _waitingCount = rows.length);
  }

  void _refresh() {
    setState(() {
      _loansFuture = _fetchPendingLoans();
    });
    _countWaiting();
  }

  Future<void> _confirmFund(Map<String, dynamic> loan) async {
    final borrowerName = loan['profiles']?['full_name'] ?? 'Tanpa nama';

    final setuju = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Danai pinjaman ini?'),
        content: Text(
          '$borrowerName\n'
          'Jumlah: ${formatRupiah(loan['amount'])}\n'
          'Bunga: ${loan['interest_rate']}% • ${loan['term_months']} bulan',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Danai'),
          ),
        ],
      ),
    );

    if (setuju == true) {
      await _fundLoan(loan);
    }
  }

  Future<void> _fundLoan(Map<String, dynamic> loan) async {
    final supabase = Supabase.instance.client;
    final lenderId = supabase.auth.currentUser!.id;

    try {
      // 1. Klaim pinjaman — HANYA jika masih pending & belum ada pendana
      final updated = await supabase
          .from('loans')
          .update({
            'lender_id': lenderId,
            'status': 'funded',
          })
          .eq('id', loan['id'])
          .eq('status', 'pending')
          .isFilter('lender_id', null)
          .select();

      if (updated.isEmpty) {
        _showMessage('Pinjaman ini sudah didanai pendana lain.');
        _refresh();
        return;
      }

      // 2. Catat uang bergerak
      await supabase.from('transactions').insert({
        'loan_id': loan['id'],
        'type': 'funding',
        'amount': loan['amount'],
      });

      // 3. Generate jadwal cicilan
      await _createInstallments(loan);

      _showMessage('Pendanaan berhasil');
      _refresh();
    } catch (e) {
      _showMessage('Gagal: $e');
    }
  }

  // Sekarang method sendiri, bukan nyelip di dalam _fundLoan
  Future<void> _createInstallments(Map<String, dynamic> loan) async {
    final amount = double.parse(loan['amount'].toString());
    final rate = double.parse(loan['interest_rate'].toString());
    final term = loan['term_months'] as int;

    final totalInterest = amount * (rate / 100) * (term / 12);
    final totalPayable = amount + totalInterest;
    final monthly = double.parse((totalPayable / term).toStringAsFixed(2));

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
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard Pendana'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _refresh,
          ),
          IconButton(
            icon: Badge(
              isLabelVisible: _waitingCount > 0,
              label: Text('$_waitingCount'),
              backgroundColor: Colors.red,
              child: const Icon(Icons.fact_check),
            ),
            tooltip: 'Konfirmasi pembayaran',
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const LenderConfirmationsPage()),
              );
              _refresh(); // pulang dari halaman notif -> hitung ulang badge
            },
          ),
          IconButton(
            icon: const Icon(Icons.account_balance_wallet),
            tooltip: 'Portofolio saya',
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const LenderPortfolioPage()),
              );
              _refresh(); // acc/tolak bisa terjadi di portofolio juga
            },
          ),
          IconButton(
            icon: const Icon(Icons.lock_reset),
            tooltip: 'Ganti password',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => const ChangePasswordPage()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () => Supabase.instance.client.auth.signOut(),
          ),
        ],
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _loansFuture,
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
              child: Text('Belum ada pengajuan pinjaman.'),
            );
          }

          return ListView.builder(
            itemCount: loans.length,
            itemBuilder: (context, index) {
              final loan = loans[index];
              final borrowerName =
                  loan['profiles']?['full_name'] ?? 'Tanpa nama';
              final item = loan['item_description'];
              final amountLabel = item == null || item.toString().isEmpty
                  ? formatRupiah(loan['amount'])
                  : '${formatRupiah(loan['amount'])} ($item)';

              return Card(
                margin: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 6),
                child: ListTile(
                  title: Text(amountLabel),
                  subtitle: Text(
                    '$borrowerName • bunga ${loan['interest_rate']}% • '
                    '${loan['term_months']} bulan',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _confirmFund(loan),
                ),
              );
            },
          );
        },
      ),
    );
  }
}