import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'login_page.dart';
import 'borrower_home.dart';
import 'lender_home.dart';
import 'admin_home.dart';

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: Supabase.instance.client.auth.onAuthStateChange,
      builder: (context, snapshot) {
        final session = Supabase.instance.client.auth.currentSession;

        if (session == null) {
          return const LoginPage();
        }

        // Sudah login -> serahkan ke widget pengambil profil yang tahan banting
        return ProfileRouter(userId: session.user.id);
      },
    );
  }
}

class ProfileRouter extends StatefulWidget {
  final String userId;
  const ProfileRouter({super.key, required this.userId});

  @override
  State<ProfileRouter> createState() => _ProfileRouterState();
}

class _ProfileRouterState extends State<ProfileRouter> {
  String? _role; // null = belum dapat
  bool _gagalTotal = false;

  @override
  void initState() {
    super.initState();
    _ambilProfil();
  }

  Future<void> _ambilProfil() async {
    // Coba maksimal 5 kali, jeda 1 detik — mengatasi race condition
    // saat profil baru saja di-insert setelah registrasi.
    for (var percobaan = 0; percobaan < 5; percobaan++) {
      final data = await Supabase.instance.client
          .from('profiles')
          .select()
          .eq('id', widget.userId)
          .maybeSingle(); // beda dari single(): baris tak ada = null, bukan error

      if (data != null) {
        if (mounted) setState(() => _role = data['role']);
        return;
      }

      await Future.delayed(const Duration(seconds: 1));
    }

    // 5 kali gagal = ada masalah nyata, jangan muter selamanya
    if (mounted) setState(() => _gagalTotal = true);
  }

  @override
  Widget build(BuildContext context) {
    if (_gagalTotal) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text('Profil tidak ditemukan.'),
              TextButton(
                onPressed: () => Supabase.instance.client.auth.signOut(),
                child: const Text('Kembali ke login'),
              ),
            ],
          ),
        ),
      );
    }

    if (_role == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (_role == 'admin') return const AdminHome();
    if (_role == 'borrower') return const BorrowerHome();
    return const LenderHome();
  }
}