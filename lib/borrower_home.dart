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
        .select()
        .eq('borrower_id', myId) // HANYA pinjaman milik GUA
        .order('created_at', ascending: false);
  }

  void _refresh() {
    setState(() {
      _myLoansFuture = _fetchMyLoans();
    });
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

              return Card(
                margin:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: ListTile(
                  title: Text(amountLabel),
                  subtitle: Text(
                    'Bunga ${loan['interest_rate']}% • '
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