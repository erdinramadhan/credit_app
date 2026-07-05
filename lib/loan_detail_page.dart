import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:file_picker/file_picker.dart';
import 'app_format.dart';

class LoanDetailPage extends StatefulWidget {
  final Map<String, dynamic> loan;
  const LoanDetailPage({super.key, required this.loan});

  @override
  State<LoanDetailPage> createState() => _LoanDetailPageState();
}

class _LoanDetailPageState extends State<LoanDetailPage> {
  late Future<List<Map<String, dynamic>>> _installmentsFuture;

  @override
  void initState() {
    super.initState();
    _installmentsFuture = _fetchInstallments();
  }

  Future<List<Map<String, dynamic>>> _fetchInstallments() {
    return Supabase.instance.client
        .from('installments')
        .select()
        .eq('loan_id', widget.loan['id'])
        .order('due_date', ascending: true); // urut jatuh tempo
  }

  void _refresh() {
    setState(() {
      _installmentsFuture = _fetchInstallments();
    });
  }

  // Warna tempo untuk SATU cicilan. Logika sama dgn dashboard peminjam.
  // merah = belum lunas & due_date hari-H atau telat (<= hari ini)
  // oranye = belum lunas & due_date dalam 1-3 hari ke depan
  // null = lunas, atau masih jauh (tidak mendesak)
  Color? _dueColor(Map<String, dynamic> inst) {
    if (inst['paid_at'] != null) return null; // lunas
    final raw = inst['due_date'];
    if (raw == null) return null;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final due = DateTime.parse(raw.toString());
    final dueDate = DateTime(due.year, due.month, due.day);
    final selisihHari = dueDate.difference(today).inDays;

    if (selisihHari <= 0) return Colors.red; // hari-H atau telat
    if (selisihHari <= 3) return Colors.orange; // dalam 3 hari
    return null;
  }

  Future<void> _uploadProof(Map<String, dynamic> installment) async {
    final supabase = Supabase.instance.client;

    // 1. Pilih file — belum ada yang dikirim di tahap ini
    final result = await FilePicker.pickFiles(
      type: FileType.image,
      withData: true,
    );
    if (result == null || result.files.first.bytes == null) return;

    final file = result.files.first;

    // 2. PREVIEW dulu: tampilkan gambar + detail, minta konfirmasi eksplisit
    if (!mounted) return;
    final kirim = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Kirim bukti ini?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Cicilan jatuh tempo ${installment['due_date']}\n'
                '${formatRupiah(installment['amount_due'])}'),
            const SizedBox(height: 12),
            // Render gambar langsung dari bytes di memori
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 300),
              child: Image.memory(file.bytes!),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Kirim'),
          ),
        ],
      ),
    );
    if (kirim != true) return; // batal = nol jejak, bisa pilih ulang

    try {
      // 3. BARU upload — hanya setelah konfirmasi
      final ext = file.name.split('.').last;
      final path =
          '${installment['id']}_${DateTime.now().millisecondsSinceEpoch}.$ext';

      await supabase.storage
          .from('payment-proofs')
          .uploadBinary(path, file.bytes!);

      // 4. Catat di cicilan — guard tetap sama
      final updated = await supabase
          .from('installments')
          .update({
            'proof_url': path,
            'submitted_at': DateTime.now().toIso8601String(),
          })
          .eq('id', installment['id'])
          .isFilter('submitted_at', null)
          .isFilter('paid_at', null)
          .select();

      if (updated.isEmpty) {
        _showMessage('Bukti untuk cicilan ini sudah pernah diajukan.');
        _refresh();
        return;
      }

      _showMessage('Bukti terkirim. Menunggu konfirmasi pendana.');
      _refresh();
    } catch (e) {
      _showMessage('Gagal upload: $e');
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
    final loan = widget.loan;
    final item = loan['item_description'];
    final amountLabel = item == null || item.toString().isEmpty
        ? formatRupiah(loan['amount'])
        : '${formatRupiah(loan['amount'])} ($item)';

    return Scaffold(
      appBar: AppBar(title: const Text('Detail Pinjaman')),
      body: Column(
        children: [
          // Ringkasan pinjaman
          Card(
            margin: const EdgeInsets.all(16),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(amountLabel,
                      style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 4),
                  Text('${loan['term_months']} bulan'),
                ],
              ),
            ),
          ),
          // Daftar cicilan
          Expanded(
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: _installmentsFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                      child: Text('Gagal memuat: ${snapshot.error}'));
                }

                final items = snapshot.data ?? [];

                if (items.isEmpty) {
                  return const Center(
                    child: Text(
                      'Belum ada jadwal cicilan.\n'
                      'Cicilan muncul setelah pinjaman didanai.',
                      textAlign: TextAlign.center,
                    ),
                  );
                }

                return ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final inst = items[index];
                    final isPaid = inst['paid_at'] != null;
                    final isWaiting =
                        !isPaid && inst['submitted_at'] != null;
                    final dueColor = _dueColor(inst);

                    return ListTile(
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
                      title: Text(formatRupiah(inst['amount_due'])),
                      subtitle: Text(
                        'Jatuh tempo: ${inst['due_date']}',
                        style: TextStyle(
                          color: dueColor,
                          fontWeight: dueColor == null
                              ? FontWeight.normal
                              : FontWeight.bold,
                        ),
                      ),
                      trailing: isPaid
                          ? const Text('LUNAS')
                          : isWaiting
                              ? const Text('MENUNGGU')
                              : FilledButton(
                                  onPressed: () => _uploadProof(inst),
                                  child: const Text('Bayar'),
                                ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}