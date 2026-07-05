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
  late Future<List<Map<String, dynamic>>> _requestsFuture;

  @override
  void initState() {
    super.initState();
    _usersFuture = _fetchUsers();
    _txFuture = _fetchTransactions();
    _requestsFuture = _fetchRequests();
  }

  Future<List<Map<String, dynamic>>> _fetchUsers() {
    return Supabase.instance.client
        .from('profiles')
        .select()
        .order('created_at', ascending: false);
  }

  Future<List<Map<String, dynamic>>> _fetchTransactions() {
    return Supabase.instance.client
        .from('transactions')
        .select('*, loans(*, profiles!borrower_id(full_name))')
        .order('created_at', ascending: false);
  }

  Future<List<Map<String, dynamic>>> _fetchRequests() {
    return Supabase.instance.client
        .from('profile_change_requests')
        .select(
            '*, profiles!user_id(full_name, ktp_number, phone_number, emergency_contact_name, emergency_contact_phone, ktp_url, ktp_selfie_url)')
        .eq('status', 'pending')
        .order('created_at', ascending: false);
  }

  void _refresh() {
    setState(() {
      _usersFuture = _fetchUsers();
      _txFuture = _fetchTransactions();
      _requestsFuture = _fetchRequests();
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
      if (mounted) Navigator.pop(context);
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

  // ---------- Aksi Pengajuan Perubahan ----------

  // Pindahkan foto usulan (request-*) ke path final, ganti foto lama.
  // Dipanggil HANYA kalau foto memang baru (path mengandung '/request-').
  Future<String> _promotePhoto(
      String reqPath, String? currentFinalPath) async {
    final storage =
        Supabase.instance.client.storage.from('KYC-Documents');
    // request-ktp.jpg -> ktp.jpg ; request-ktp-selfie.jpg -> ktp-selfie.jpg
    final finalPath = reqPath.replaceFirst('request-', '');

    // Hapus file lama + calon-tujuan supaya move tidak kena 409 & tak jadi orphan.
    final toRemove = <String>{finalPath};
    if (currentFinalPath != null) toRemove.add(currentFinalPath);
    try {
      await storage.remove(toRemove.toList());
    } catch (_) {
      // abaikan: file mungkin memang belum ada
    }

    await storage.move(reqPath, finalPath);
    return finalPath;
  }

  Future<void> _approveRequest(Map<String, dynamic> r) async {
    final ok = await _confirmDialog(
        'Setujui pengajuan?', 'Nilai usulan akan menimpa profil user.');
    if (ok != true) return;

    final supabase = Supabase.instance.client;
    final userId = r['user_id'] as String;
    final p = (r['profiles'] as Map<String, dynamic>?) ?? {};

    try {
      // 1. Tentukan path foto final (promote hanya kalau foto baru).
      String? finalKtp = r['ktp_url'] as String?;
      if (finalKtp != null && finalKtp.contains('/request-')) {
        finalKtp = await _promotePhoto(finalKtp, p['ktp_url'] as String?);
      }
      String? finalSelfie = r['ktp_selfie_url'] as String?;
      if (finalSelfie != null && finalSelfie.contains('/request-')) {
        finalSelfie =
            await _promotePhoto(finalSelfie, p['ktp_selfie_url'] as String?);
      }

      // 2. Salin nilai usulan ke profiles. .select() WAJIB (cek RLS diam-diam).
      final updated = await supabase
          .from('profiles')
          .update({
            'full_name': r['full_name'] ?? p['full_name'],
            'ktp_number': r['ktp_number'],
            'phone_number': r['phone_number'],
            'emergency_contact_name': r['emergency_contact_name'],
            'emergency_contact_phone': r['emergency_contact_phone'],
            'ktp_url': finalKtp,
            'ktp_selfie_url': finalSelfie,
          })
          .eq('id', userId)
          .select();

      if (updated.isEmpty) {
        _showMessage('Gagal: update profil ditolak (RLS?).');
        return;
      }

      // 3. Tandai request approved.
      await supabase
          .from('profile_change_requests')
          .update({'status': 'approved'}).eq('id', r['id']);

      _showMessage('Pengajuan disetujui.');
      _refresh();
    } catch (e) {
      _showMessage('Gagal menyetujui: $e');
    }
  }

  Future<void> _rejectRequest(Map<String, dynamic> r) async {
    final ok = await _confirmDialog(
        'Tolak pengajuan?', 'Profil user tidak diubah.');
    if (ok != true) return;

    try {
      await Supabase.instance.client
          .from('profile_change_requests')
          .update({'status': 'rejected'}).eq('id', r['id']);
      _showMessage('Pengajuan ditolak.');
      _refresh();
    } catch (e) {
      _showMessage('Gagal menolak: $e');
    }
  }

  Future<bool?> _confirmDialog(String title, String body) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Ya'),
          ),
        ],
      ),
    );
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

  Widget _diffRow(String label, dynamic oldVal, dynamic newVal) {
    final o = (oldVal ?? '-').toString();
    final n = (newVal ?? '-').toString();
    final changed = o != n;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(fontSize: 12, color: Colors.grey)),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text('Lama: $o')),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4),
                child: Icon(Icons.arrow_forward, size: 14),
              ),
              Expanded(
                child: Text(
                  'Usulan: $n',
                  style: TextStyle(
                    fontWeight:
                        changed ? FontWeight.bold : FontWeight.normal,
                    color: changed ? Colors.blue : null,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // Baris status foto: apakah user mengajukan foto BARU atau tidak.
  // Sinyal sama dgn approve: foto baru = path mengandung '/request-'.
  Widget _photoDiffRow(String label, String? oldPath, String? reqPath) {
    final changed = reqPath != null && reqPath.contains('/request-');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              changed ? '$label: diganti' : '$label: tidak diubah',
              style: TextStyle(
                fontWeight: changed ? FontWeight.bold : FontWeight.normal,
                color: changed ? Colors.blue : Colors.grey,
              ),
            ),
          ),
          if (changed && oldPath != null)
            TextButton(
              onPressed: () => _viewKycImage(oldPath),
              child: const Text('Lama'),
            ),
          if (reqPath != null)
            TextButton(
              onPressed: () => _viewKycImage(reqPath),
              child: Text(changed ? 'Usulan' : 'Lihat'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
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
            Tab(text: 'Pengajuan', icon: Icon(Icons.assignment)),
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
          // ===== TAB 3: PENGAJUAN =====
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _requestsFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(child: Text('Gagal memuat: ${snapshot.error}'));
              }
              final reqs = snapshot.data ?? [];
              if (reqs.isEmpty) {
                return const Center(
                    child: Text('Belum ada pengajuan perubahan.'));
              }
              return ListView.builder(
                itemCount: reqs.length,
                itemBuilder: (context, i) {
                  final r = reqs[i];
                  final p = r['profiles'] ?? {};
                  final nama = p['full_name'] ?? 'Tanpa nama';
                  final tgl = r['created_at'].toString().substring(0, 10);
                  return Card(
                    margin: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 6),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('$nama  •  diajukan $tgl',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold)),
                          const Divider(),
                          _diffRow('Nama', p['full_name'], r['full_name']),
                          _diffRow(
                              'NIK', p['ktp_number'], r['ktp_number']),
                          _diffRow('Telepon', p['phone_number'],
                              r['phone_number']),
                          _diffRow(
                              'Kontak darurat (nama)',
                              p['emergency_contact_name'],
                              r['emergency_contact_name']),
                          _diffRow(
                              'Kontak darurat (telp)',
                              p['emergency_contact_phone'],
                              r['emergency_contact_phone']),
                          const SizedBox(height: 4),
                          _photoDiffRow('Foto KTP', p['ktp_url'], r['ktp_url']),
                          _photoDiffRow('Selfie', p['ktp_selfie_url'],
                              r['ktp_selfie_url']),
                          const Divider(),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              OutlinedButton(
                                onPressed: () => _rejectRequest(r),
                                child: const Text('Tolak'),
                              ),
                              const SizedBox(width: 8),
                              FilledButton(
                                onPressed: () => _approveRequest(r),
                                child: const Text('Setujui'),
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
        ]),
      ),
    );
  }
}