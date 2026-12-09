import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseConfig {
  static const String projectUrl =
      'https://ptgvigyaevsvgrcohjgf.supabase.co';

  static const String publishableKey =
      'sb_publishable_Ntn4mnEe1y9pC5P3bUgJ5Q_OukiMM4b';

  static Future<void> initialize() async {
    await Supabase.initialize(
      url: projectUrl,
      publishableKey: publishableKey,
    );
  }
}
