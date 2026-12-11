import 'package:supabase_flutter/supabase_flutter.dart';

class SupabasePlayerService {
  final SupabaseClient _client = Supabase.instance.client;

  Future<List<Map<String, dynamic>>> getPlayers() async {
    final rows = await _client
        .from('players')
        .select('id,name,photo_url,batting_style,bowling_style,role')
        .order('name');
    return (rows as List).map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<List<Map<String, dynamic>>> getTeamPlayers(String teamId) async {
    final rows = await _client
        .from('team_players')
        .select('team_id,player_id,is_captain,is_wicketkeeper,jersey_number,players(id,name,photo_url,batting_style,bowling_style,role)')
        .eq('team_id', teamId);
    final result = (rows as List).map((row) {
      final player = Map<String, dynamic>.from(row['players'] as Map);
      player['isCaptain'] = row['is_captain'] == true;
      player['isWicketkeeper'] = row['is_wicketkeeper'] == true;
      player['jerseyNumber'] = row['jersey_number'];
      return player;
    }).toList();
    result.sort((a, b) => a['name'].toString().compareTo(b['name'].toString()));
    return result;
  }

  Future<String> addPlayer({
    required String name,
    required String battingStyle,
    required String bowlingStyle,
    required String role,
    String? photoUrl,
    String? mobileNumber,
  }) async {
    final row = await _client.from('players').insert({
      'name': name.trim(),
      'batting_style': battingStyle,
      'bowling_style': bowlingStyle,
      'role': role,
      'photo_url': photoUrl?.trim().isEmpty == true ? null : photoUrl?.trim(),
    }).select('id').single();
    final id = row['id'].toString();

    final phone = mobileNumber?.trim() ?? '';
    if (phone.isNotEmpty) {
      await _client.from('player_private_contacts').insert({
        'player_id': id,
        'mobile_number': phone,
      });
    }
    return id;
  }

  Future<void> addPlayerToTeam(String teamId, String playerId) async {
    await _client.from('team_players').insert({
      'team_id': teamId,
      'player_id': playerId,
    });
  }

  Future<void> removePlayerFromTeam(String teamId, String playerId) async {
    await _client.from('team_players')
        .delete()
        .eq('team_id', teamId)
        .eq('player_id', playerId);
  }

  Future<void> setCaptain(String teamId, String playerId) async {
    await _client.from('team_players')
        .update({'is_captain': false})
        .eq('team_id', teamId);
    await _client.from('team_players')
        .update({'is_captain': true})
        .eq('team_id', teamId)
        .eq('player_id', playerId);
  }

  Future<void> setWicketkeeper(String teamId, String playerId) async {
    await _client.from('team_players')
        .update({'is_wicketkeeper': false})
        .eq('team_id', teamId);
    await _client.from('team_players')
        .update({'is_wicketkeeper': true})
        .eq('team_id', teamId)
        .eq('player_id', playerId);
  }
}
