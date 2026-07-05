import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'create_loan_page.dart';
import 'loan_detail_page.dart';
import 'app_format.dart';
import 'complete_profile_page.dart';
import 'change_password_page.dart';

class BorrowerHome extends StatefulWidget {
  const BorrowerHome({super.key});

  @override
  State<BorrowerHome> createState() => _BorrowerHomeState();
}

class _BorrowerHomeState extends State<BorrowerHome> {
  late Future<List<Map<String, dynamic>>> _myLoansFuture;

  @override
  void initState() {
    super.initState();
    _myLoansFuture = _fetchMyLoans();
  }

  Future<List<Map<String, dynamic>>> _fetchMyLoans() {
    final myId = Supabase.instance.client.auth.currentUser!.id;

    return Supabase.instance.client
        .from('loans')
        .select('*, installments(due_date, paid_at, submitted_at)')
        .eq('borrower_id', myId) // HANYA pinjaman milik GUA
        .order('created_at', ascending: false);
  }

  void _refresh() {
    setState(() {
      _myLoansFuture = _fetchMyLoans();
    });
  }

  // Warna indikator jatuh tempo untuk satu loan.
  // merah = ada cicilan belum lunas yang hari-H atau telat (due_date <= hari ini)
  // kuning = ada cicilan belum lunas yang jatuh tempo dalam 1-3 hari ke depan
  // null = tidak ada yang mendesak (atau loan belum punya cicilan)
  // Prioritas: merah menang atas kuning.
  Color? _dueColor(Map<String, dynamic> loan) {
    final cicilan =
        (loan['installments'] as List?)?.cast<Map<String, dynamic>>() ?? [];

    // Bandingkan pada level tanggal saja (buang komponen jam).
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    bool adaMerah = false;
    bool adaKuning = false;

    for (final c in cicilan) {
      if (c['paid_at'] != null) continue; // sudah lunas, abaikan
      final raw = c['due_date'];
      if (raw == null) continue;

      final due = DateTime.parse(raw.toString());
      final dueDate = DateTime(due.year, due.month, due.day);
      final selisihHari = dueDate.difference(today).inDays;

      if (selisihHari <= 0) {
        adaMerah = true; // hari-H atau sudah telat
      } else if (selisihHari <= 3) {
        adaKuning = true; // akan jatuh tempo dalam 3 hari
      }
    }

    if (adaMerah) return Colors.red;
    if (adaKuning) return Colors.orange;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard Peminjam'),
        actions: [
          IconButton(
            icon: const Icon(Icons.person),
            tooltip: 'Lengkapi profil',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => const CompleteProfilePage()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _refresh,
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
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('Ajukan Pinjaman'),
        onPressed: () async {
          // Tunggu sampai user balik dari halaman form,
          // lalu muat ulang daftar agar pengajuan baru langsung tampil
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const CreateLoanPage()),
          );
          _refresh();
        },
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _myLoansFuture,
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
              child: Text('Belum ada pinjaman. Ajukan lewat tombol di bawah.'),
            );
          }

          return ListView.builder(
            itemCount: loans.length,
            itemBuilder: (context, index) {
              final loan = loans[index];
              final item = loan['item_description'];
              final amountLabel = item == null || item.toString().isEmpty
                  ? formatRupiah(loan['amount'])
                  : '${formatRupiah(loan['amount'])} ($item)';

              final dueColor = _dueColor(loan);

              return Card(
                margin:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: ListTile(
                  leading: dueColor == null
                      ? null
                      : Icon(Icons.circle, color: dueColor, size: 14),
                  title: Text(amountLabel),
                  subtitle: Text(
                    '${loan['term_months']} bulan',
                  ),
                  trailing: Chip(label: Text(loan['status'])),
                  onTap: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => LoanDetailPage(loan: loan),
                      ),
                    );
                    _refresh(); // status bisa berubah setelah bayar
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}