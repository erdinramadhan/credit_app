import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'app_format.dart';

class AdminHome extends StatefulWidget {
  const AdminHome({super.key});

  @override
  State<AdminHome> createState() => _AdminHomeState();
}

class _AdminHomeState extends State<AdminHome> {
  late Future<List<Map<String, dynamic>>> _usersFuture;
  late Future<List<Map<String, dynamic>>> _txFuture;

  @override
  void initState() {
    super.initState();
    _usersFuture = _fetchUsers();
    _txFuture = _fetchTransactions();
  }

  Future<List<Map<String, dynamic>>> _fetchUsers() {
    return Supabase.instance.client
        .from('profiles')
        .select()
        .order('created_at', ascending: false);
  }

  Future<List<Map<String, dynamic>>> _fetchTransactions() {
    // Transaksi + info pinjaman + nama peminjamnya
    return Supabase.instance.client
        .from('transactions')
        .select('*, loans(*, profiles!borrower_id(full_name))')
        .order('created_at', ascending: false);
  }

  void _refresh() {
    setState(() {
      _usersFuture = _fetchUsers();
      _txFuture = _fetchTransactions();
    });
  }

  // ---------- Aksi KYC ----------

  Future<void> _setKycStatus(String userId, String status) async {
    try {
      await Supabase.instance.client
          .from('profiles')
          .update({'kyc_status': status})
          .eq('id', userId);
      _showMessage(status == 'verified'
          ? 'Profil diverifikasi.'
          : 'Profil dikembalikan ke draft.');
      if (mounted) Navigator.pop(context); // tutup detail
      _refresh();
    } catch (e) {
      _showMessage('Gagal: $e');
    }
  }

  Future<void> _viewKycImage(String path) async {
    try {
      final url = await Supabase.instance.client.storage
          .from('KYC-Documents')
          .createSignedUrl(path, 60);

      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (context) => Dialog(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 500),
              child: Image.network(url),
            ),
          ),
        ),
      );
    } catch (e) {
      _showMessage('Gagal membuka gambar: $e');
    }
  }

  void _openUserDetail(Map<String, dynamic> u) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(u['full_name'] ?? 'Tanpa nama'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Role: ${u['role']}'),
              Text('Status KYC: ${u['kyc_status']}'),
              const Divider(),
              Text('NIK: ${u['ktp_number'] ?? '-'}'),
              Text('Telepon: ${u['phone_number'] ?? '-'}'),
              Text('Kontak darurat: '
                  '${u['emergency_contact_name'] ?? '-'} '
                  '(${u['emergency_contact_phone'] ?? '-'})'),
              const SizedBox(height: 8),
              if (u['ktp_url'] != null)
                TextButton.icon(
                  icon: const Icon(Icons.badge),
                  label: const Text('Lihat foto KTP'),
                  onPressed: () => _viewKycImage(u['ktp_url']),
                ),
              if (u['ktp_selfie_url'] != null)
                TextButton.icon(
                  icon: const Icon(Icons.face),
                  label: const Text('Lihat selfie dengan KTP'),
                  onPressed: () => _viewKycImage(u['ktp_selfie_url']),
                ),
            ],
          ),
        ),
        actions: [
          if (u['kyc_status'] != 'draft')
            OutlinedButton(
              onPressed: () => _setKycStatus(u['id'], 'draft'),
              child: const Text('Tolak (ke draft)'),
            ),
          if (u['kyc_status'] != 'verified')
            FilledButton(
              onPressed: () => _setKycStatus(u['id'], 'verified'),
              child: const Text('Verifikasi'),
            ),
        ],
      ),
    );
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text)),
    );
  }

  // ---------- Tampilan ----------

  Color _kycColor(String status) {
    switch (status) {
      case 'verified':
        return Colors.green;
      case 'submitted':
        return Colors.orange;
      default:
        return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Dashboard Admin'),
          actions: [
            IconButton(icon: const Icon(Icons.refresh), onPressed: _refresh),
            IconButton(
              icon: const Icon(Icons.logout),
              onPressed: () => Supabase.instance.client.auth.signOut(),
            ),
          ],
          bottom: const TabBar(tabs: [
            Tab(text: 'Pengguna', icon: Icon(Icons.people)),
            Tab(text: 'Transaksi', icon: Icon(Icons.receipt_long)),
          ]),
        ),
        body: TabBarView(children: [
          // ===== TAB 1: PENGGUNA =====
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _usersFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(child: Text('Gagal memuat: ${snapshot.error}'));
              }
              final users = snapshot.data ?? [];
              if (users.isEmpty) {
                return const Center(child: Text('Belum ada pengguna.'));
              }
              return ListView.builder(
                itemCount: users.length,
                itemBuilder: (context, i) {
                  final u = users[i];
                  final status = u['kyc_status'] ?? 'draft';
                  return Card(
                    margin: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 4),
                    child: ListTile(
                      title: Text(u['full_name'] ?? 'Tanpa nama'),
                      subtitle: Text(u['role'] ?? '-'),
                      trailing: Chip(
                        label: Text(status,
                            style: const TextStyle(color: Colors.white)),
                        backgroundColor: _kycColor(status),
                      ),
                      onTap: () => _openUserDetail(u),
                    ),
                  );
                },
              );
            },
          ),
          // ===== TAB 2: TRANSAKSI =====
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _txFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(child: Text('Gagal memuat: ${snapshot.error}'));
              }
              final txs = snapshot.data ?? [];
              if (txs.isEmpty) {
                return const Center(child: Text('Belum ada transaksi.'));
              }
              return ListView.builder(
                itemCount: txs.length,
                itemBuilder: (context, i) {
                  final tx = txs[i];
                  final borrower = tx['loans']?['profiles']?['full_name'] ??
                      'Tanpa nama';
                  final isFunding = tx['type'] == 'funding';
                  return ListTile(
                    leading: Icon(
                      isFunding ? Icons.trending_up : Icons.trending_down,
                      color: isFunding ? Colors.blue : Colors.green,
                    ),
                    title: Text(
                        '${isFunding ? 'Pendanaan' : 'Cicilan'} — ${formatRupiah(tx['amount'])}'),
                    subtitle: Text(
                        'Peminjam: $borrower • ${tx['created_at'].toString().substring(0, 10)}'),
                  );
                },
              );
            },
          ),
        ]),
      ),
    );
  }
}