import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseTournamentService {
  final SupabaseClient _client = Supabase.instance.client;

  Future<String> saveTournament({
    required String tournamentName,
    required int tournamentYear,
    required DateTime startDate,
  }) async {
    final row = await _client.from('tournaments').insert({
      'tournament_name': tournamentName,
      'tournament_year': tournamentYear,
      'start_date': startDate.toIso8601String().split('T').first,
    }).select('id').single();
    return row['id'].toString();
  }

  Future<List<Map<String, dynamic>>> getTournaments() async {
    final rows = await _client.from('tournaments')
        .select('id,tournament_name,tournament_year,start_date,status')
        .order('start_date', ascending: false);
    return (rows as List).map((row) => {
      'tournamentId': row['id'],
      'tournamentName': row['tournament_name'] ?? 'Unnamed Tournament',
      'tournamentYear': row['tournament_year'] ?? '',
      'startDate': row['start_date'] ?? '',
      'status': row['status'] ?? 'active',
    }).toList();
  }

  Future<void> deleteTournament(String tournamentId) async {
    await _client.from('tournaments').delete().eq('id', tournamentId);
  }
}
