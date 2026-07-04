import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  // Controller = "pegangan" untuk membaca isi kolom input
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _nameController = TextEditingController();

  bool _isRegisterMode = false; // false = login, true = register
  String _selectedRole = 'borrower'; // pilihan role saat register
  bool _isLoading = false; // true selama nunggu server, buat disable tombol

  final _supabase = Supabase.instance.client;

  Future<void> _submit() async {
    setState(() => _isLoading = true);

    try {
      if (_isRegisterMode) {
        // 1. Bikin akun di Supabase Auth
        final response = await _supabase.auth.signUp(
          email: _emailController.text.trim(),
          password: _passwordController.text,
        );

        // 2. Bikin baris profil di tabel profiles
        final userId = response.user!.id;
        await _supabase.from('profiles').insert({
          'id': userId,
          'full_name': _nameController.text.trim(),
          'role': _selectedRole,
        });

        _showMessage('Registrasi berhasil');
      } else {
        // Login biasa
        await _supabase.auth.signInWithPassword(
          email: _emailController.text.trim(),
          password: _passwordController.text,
        );

        _showMessage('Login berhasil');
      }
    } on AuthException catch (e) {
      _showMessage('Gagal: ${e.message}');
    } catch (e) {
      _showMessage('Error: $e');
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isRegisterMode ? 'Daftar Akun' : 'Login'),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Kolom nama & pilihan role: cuma muncul di mode register
                if (_isRegisterMode) ...[
                  TextField(
                    controller: _nameController,
                    decoration: const InputDecoration(labelText: 'Nama lengkap'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _selectedRole,
                    decoration: const InputDecoration(labelText: 'Daftar sebagai'),
                    items: const [
                      DropdownMenuItem(value: 'borrower', child: Text('Peminjam')),
                      DropdownMenuItem(value: 'lender', child: Text('Pendana')),
                    ],
                    onChanged: (value) => setState(() => _selectedRole = value!),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: _emailController,
                  decoration: const InputDecoration(labelText: 'Email'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _passwordController,
                  obscureText: true, // sembunyikan password
                  decoration: const InputDecoration(labelText: 'Password'),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _isLoading ? null : _submit,
                    child: Text(_isRegisterMode ? 'Daftar' : 'Masuk'),
                  ),
                ),
                TextButton(
                  onPressed: () =>
                      setState(() => _isRegisterMode = !_isRegisterMode),
                  child: Text(_isRegisterMode
                      ? 'Sudah punya akun? Login'
                      : 'Belum punya akun? Daftar'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}