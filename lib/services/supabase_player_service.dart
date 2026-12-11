import 'package:supabase_flutter/supabase_flutter.dart';

class SupabasePlayerService {
  final SupabaseClient _client = Supabase.instance.client;

  Future<List<Map<String, dynamic>>> getPlayers() async {
    final rows = await _client.from('players').select('id,player_name,photo_url,mobile_number,batting_style,bowling_style,player_role').order('player_name');
    return (rows as List).map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<List<Map<String, dynamic>>> getTeamSquad(String teamId) async {
    final rows = await _client.from('team_players')
        .select('player:players(id,player_name,photo_url,mobile_number,batting_style,bowling_style,player_role)')
        .eq('team_id', teamId).order('added_at');
    return (rows as List).map((row) => Map<String, dynamic>.from(row['player'] as Map)).toList();
  }

  Future<String> createPlayer({required String playerName, String? mobileNumber, String? battingStyle, String? bowlingStyle, String? playerRole, String? photoUrl}) async {
    final row = await _client.from('players').insert({
      'player_name': playerName.trim(),
      'mobile_number': _blankToNull(mobileNumber),
      'batting_style': battingStyle,
      'bowling_style': bowlingStyle,
      'player_role': playerRole,
      'photo_url': _blankToNull(photoUrl),
    }).select('id').single();
    return row['id'].toString();
  }

  Future<void> assignPlayer(String teamId, String playerId) async {
    await _client.from('team_players').insert({'team_id': teamId, 'player_id': playerId});
  }

  Future<void> removePlayerFromSquad(String teamId, String playerId) async {
    await _client.from('team_players').delete().eq('team_id', teamId).eq('player_id', playerId);
  }

  String? _blankToNull(String? value) {
    final trimmed = value?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }
}
