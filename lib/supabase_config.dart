// Konfigurasi koneksi Supabase.
// anon key aman di sini karena semua akses dibatasi RLS.
// JANGAN PERNAH menaruh service_role key di file mana pun di project ini.

const String supabaseUrl = 'https://iovkwcrkwtcfqmiiirbb.supabase.co';
const String supabaseAnonKey = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Imlvdmt3Y3Jrd3RjZnFtaWlpcmJiIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODMxNzkxNzYsImV4cCI6MjA5ODc1NTE3Nn0.OPeLtvZx2wRHQbavO0_U89quSyY3gEivn8jkY4fWdqQ';