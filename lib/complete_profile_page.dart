import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:file_picker/file_picker.dart';

class CompleteProfilePage extends StatefulWidget {
  const CompleteProfilePage({super.key});

  @override
  State<CompleteProfilePage> createState() => _CompleteProfilePageState();
}

class _CompleteProfilePageState extends State<CompleteProfilePage> {
  final _nameController = TextEditingController();
  final _ktpNumberController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emergencyNameController = TextEditingController();
  final _emergencyPhoneController = TextEditingController();

  Uint8List? _ktpBytes;
  String? _ktpFileName;
  Uint8List? _selfieBytes;
  String? _selfieFileName;

  String? _existingKtpUrl;
  String? _existingSelfieUrl;

  String _kycStatus = 'draft';
  bool _hasPendingRequest = false;
  bool _isLoading = false;

  bool get _isVerified => _kycStatus == 'verified';
  bool get _isLockedByPending => _hasPendingRequest;

  @override
  void initState() {
    super.initState();
    _loadExisting();
  }

  Future<void> _loadExisting() async {
    final supabase = Supabase.instance.client;
    final myId = supabase.auth.currentUser!.id;

    final data =
        await supabase.from('profiles').select().eq('id', myId).single();

    // Cek apakah masih ada pengajuan yang menunggu
    final pending = await supabase
        .from('profile_change_requests')
        .select('id')
        .eq('user_id', myId)
        .eq('status', 'pending');

    if (!mounted) return;
    setState(() {
      _nameController.text = data['full_name'] ?? '';
      _ktpNumberController.text = data['ktp_number'] ?? '';
      _phoneController.text = data['phone_number'] ?? '';
      _emergencyNameController.text = data['emergency_contact_name'] ?? '';
      _emergencyPhoneController.text = data['emergency_contact_phone'] ?? '';
      _existingKtpUrl = data['ktp_url'];
      _existingSelfieUrl = data['ktp_selfie_url'];
      _kycStatus = data['kyc_status'] ?? 'draft';
      _hasPendingRequest = pending.isNotEmpty;
    });
  }

  Future<void> _pickImage(bool isKtp) async {
    if (_isLockedByPending) return;

    final result = await FilePicker.pickFiles(
      type: FileType.image,
      withData: true,
    );
    if (result == null || result.files.first.bytes == null) return;

    setState(() {
      if (isKtp) {
        _ktpBytes = result.files.first.bytes;
        _ktpFileName = result.files.first.name;
      } else {
        _selfieBytes = result.files.first.bytes;
        _selfieFileName = result.files.first.name;
      }
    });
  }

  // Validasi bersama untuk simpan langsung maupun ajukan perubahan
  bool _validate() {
    final digitsOnly = RegExp(r'^[0-9]+$');
    final ktpNumber = _ktpNumberController.text.trim();
    final phone = _phoneController.text.trim();
    final emergencyPhone = _emergencyPhoneController.text.trim();

    if (ktpNumber.isNotEmpty &&
        (ktpNumber.length != 16 || !digitsOnly.hasMatch(ktpNumber))) {
      _showMessage('No. KTP (NIK) harus tepat 16 digit angka');
      return false;
    }
    if (phone.isNotEmpty &&
        (!phone.startsWith('0') ||
            phone.length < 10 ||
            !digitsOnly.hasMatch(phone))) {
      _showMessage('No. telepon harus diawali 0 dan minimal 10 digit');
      return false;
    }
    if (emergencyPhone.isNotEmpty &&
        (!emergencyPhone.startsWith('0') ||
            emergencyPhone.length < 10 ||
            !digitsOnly.hasMatch(emergencyPhone))) {
      _showMessage(
          'No. telepon kontak darurat harus diawali 0 dan minimal 10 digit');
      return false;
    }
    return true;
  }

  String? _emptyToNull(String s) => s.trim().isEmpty ? null : s.trim();

  Future<String?> _uploadPhoto({
    required Uint8List? bytes,
    required String? fileName,
    required String? fallbackPath,
    required String baseName, // 'ktp' / 'ktp-selfie' / 'request-ktp' / ...
  }) async {
    if (bytes == null) return fallbackPath;

    final supabase = Supabase.instance.client;
    final myId = supabase.auth.currentUser!.id;
    final ext = fileName!.split('.').last;
    final path = '$myId/$baseName.$ext';

    await supabase.storage.from('KYC-Documents').uploadBinary(
          path,
          bytes,
          fileOptions: const FileOptions(upsert: true),
        );
    return path;
  }

  // Jalur 1: profil belum verified -> simpan langsung ke profiles
  Future<void> _saveDirect() async {
    if (!_validate()) return;
    setState(() => _isLoading = true);

    try {
      final supabase = Supabase.instance.client;
      final myId = supabase.auth.currentUser!.id;

      final ktpPath = await _uploadPhoto(
        bytes: _ktpBytes,
        fileName: _ktpFileName,
        fallbackPath: _existingKtpUrl,
        baseName: 'ktp',
      );
      final selfiePath = await _uploadPhoto(
        bytes: _selfieBytes,
        fileName: _selfieFileName,
        fallbackPath: _existingSelfieUrl,
        baseName: 'ktp-selfie',
      );

      // .select() WAJIB: tanpa ini penolakan RLS lolos diam-diam (bug kemarin)
      final updated = await supabase
          .from('profiles')
          .update({
            'full_name': _emptyToNull(_nameController.text) ?? 'Tanpa nama',
            'ktp_number': _emptyToNull(_ktpNumberController.text),
            'phone_number': _emptyToNull(_phoneController.text),
            'emergency_contact_name':
                _emptyToNull(_emergencyNameController.text),
            'emergency_contact_phone':
                _emptyToNull(_emergencyPhoneController.text),
            'ktp_url': ktpPath,
            'ktp_selfie_url': selfiePath,
          })
          .eq('id', myId)
          .select();

      if (updated.isEmpty) {
        _showMessage('Profil terkunci — perubahan harus lewat pengajuan.');
        return;
      }

      _showMessage('Profil tersimpan');
      if (mounted) Navigator.pop(context);
    } catch (e) {
      _showMessage('Gagal: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // Jalur 2: sudah verified -> tulis pengajuan, profil asli tak disentuh
  Future<void> _submitChangeRequest() async {
    if (!_validate()) return;
    setState(() => _isLoading = true);

    try {
      final supabase = Supabase.instance.client;
      final myId = supabase.auth.currentUser!.id;

      // Guard satu-pengajuan-aktif (cek fresh, bukan andalkan state lama)
      final pending = await supabase
          .from('profile_change_requests')
          .select('id')
          .eq('user_id', myId)
          .eq('status', 'pending');
      if (pending.isNotEmpty) {
        _showMessage('Masih ada pengajuan yang menunggu persetujuan.');
        await _loadExisting();
        return;
      }

      // Foto usulan ke path TERPISAH agar foto terverifikasi tak tertimpa
      final ktpPath = await _uploadPhoto(
        bytes: _ktpBytes,
        fileName: _ktpFileName,
        fallbackPath: _existingKtpUrl,
        baseName: 'request-ktp',
      );
      final selfiePath = await _uploadPhoto(
        bytes: _selfieBytes,
        fileName: _selfieFileName,
        fallbackPath: _existingSelfieUrl,
        baseName: 'request-ktp-selfie',
      );

      await supabase.from('profile_change_requests').insert({
        'user_id': myId,
        'full_name': _emptyToNull(_nameController.text),
        'ktp_number': _emptyToNull(_ktpNumberController.text),
        'phone_number': _emptyToNull(_phoneController.text),
        'emergency_contact_name': _emptyToNull(_emergencyNameController.text),
        'emergency_contact_phone':
            _emptyToNull(_emergencyPhoneController.text),
        'ktp_url': ktpPath,
        'ktp_selfie_url': selfiePath,
      });

      _showMessage('Pengajuan terkirim. Menunggu persetujuan admin.');
      if (mounted) Navigator.pop(context);
    } catch (e) {
      _showMessage('Gagal: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text)),
    );
  }

  Widget _statusBanner() {
    if (_isLockedByPending) {
      return const Card(
        color: Colors.orange,
        child: Padding(
          padding: EdgeInsets.all(12),
          child: Text(
            'Ada pengajuan perubahan yang sedang menunggu persetujuan admin. '
            'Form terkunci sementara.',
            style: TextStyle(color: Colors.white),
          ),
        ),
      );
    }
    if (_isVerified) {
      return const Card(
        color: Colors.green,
        child: Padding(
          padding: EdgeInsets.all(12),
          child: Text(
            'Profil TERVERIFIKASI. Perubahan data harus diajukan '
            'dan disetujui admin.',
            style: TextStyle(color: Colors.white),
          ),
        ),
      );
    }
    return const Text(
      'Data ini hanya untuk simulasi. JANGAN gunakan KTP atau data asli.',
      style: TextStyle(color: Colors.red),
    );
  }

  Widget _photoField({
    required String label,
    required Uint8List? pickedBytes,
    required String? existingPath,
    required VoidCallback onPick,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label),
        const SizedBox(height: 6),
        if (pickedBytes != null)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 150),
            child: Image.memory(pickedBytes),
          )
        else if (existingPath != null)
          const Text('Sudah terunggah',
              style: TextStyle(color: Colors.green))
        else
          const Text('Belum ada', style: TextStyle(color: Colors.grey)),
        TextButton.icon(
          icon: const Icon(Icons.upload),
          label: Text(pickedBytes != null || existingPath != null
              ? 'Ganti foto'
              : 'Pilih foto'),
          onPressed: _isLockedByPending ? null : onPick,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final canType = !_isLockedByPending;

    return Scaffold(
      appBar: AppBar(title: const Text('Lengkapi Profil')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _statusBanner(),
                const SizedBox(height: 16),
                TextField(
                  controller: _nameController,
                  enabled: canType,
                  decoration:
                      const InputDecoration(labelText: 'Nama lengkap'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _ktpNumberController,
                  enabled: canType,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  maxLength: 16,
                  decoration: const InputDecoration(
                    labelText: 'No. KTP (NIK)',
                    hintText: '16 digit — pakai nomor dummy',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _phoneController,
                  enabled: canType,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'No. telepon HP aktif',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _emergencyNameController,
                  enabled: canType,
                  decoration: const InputDecoration(
                    labelText: 'Nama kontak darurat',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _emergencyPhoneController,
                  enabled: canType,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'No. telepon kontak darurat',
                  ),
                ),
                const SizedBox(height: 20),
                _photoField(
                  label: 'Foto KTP (dummy)',
                  pickedBytes: _ktpBytes,
                  existingPath: _existingKtpUrl,
                  onPick: () => _pickImage(true),
                ),
                const SizedBox(height: 16),
                _photoField(
                  label: 'Selfie dengan KTP (dummy)',
                  pickedBytes: _selfieBytes,
                  existingPath: _existingSelfieUrl,
                  onPick: () => _pickImage(false),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: (_isLoading || _isLockedByPending)
                      ? null
                      : (_isVerified ? _submitChangeRequest : _saveDirect),
                  child: Text(_isLockedByPending
                      ? 'Menunggu persetujuan admin'
                      : _isVerified
                          ? 'Ajukan Perubahan'
                          : 'Simpan'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}