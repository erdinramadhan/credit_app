import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'supabase_config.dart';
import 'auth_gate.dart';

Future<void> main() async {
  // Pastikan mesin Flutter siap sebelum menjalankan kode async apa pun
  WidgetsFlutterBinding.ensureInitialized();

  // Nyalakan koneksi ke Supabase (sekali, di awal hidup app)
  await Supabase.initialize(
    url: supabaseUrl,
    publishableKey: supabaseAnonKey,
  );

  runApp(const CreditApp());
}

class CreditApp extends StatelessWidget {
  const CreditApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Credit App',
      home: const AuthGate());
  }
}