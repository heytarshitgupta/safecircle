import 'package:flutter_dotenv/flutter_dotenv.dart';

class EnvConstants {
  static String get supabaseUrl =>
      dotenv.env['SUPABASE_URL'] ?? 'https://your-supabase-project-id.supabase.co';

  static String get supabaseAnonKey =>
      dotenv.env['SUPABASE_ANON_KEY'] ?? 'your-supabase-anon-key-here';

  static bool get isConfigured =>
      supabaseUrl != 'https://your-supabase-project-id.supabase.co' &&
      supabaseAnonKey != 'your-supabase-anon-key-here';
}
