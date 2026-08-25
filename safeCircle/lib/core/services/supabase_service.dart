import 'package:supabase_flutter/supabase_flutter.dart';
import '../constants/env_constants.dart';

class SupabaseService {
  static Future<void> initialize() async {
    await Supabase.initialize(
      url: EnvConstants.supabaseUrl,
      // ignore: deprecated_member_use
      anonKey: EnvConstants.supabaseAnonKey,
    );
  }

  static SupabaseClient get client => Supabase.instance.client;
}
