import 'package:supabase_flutter/supabase_flutter.dart';

class SupabasePlayerService {
  final SupabaseClient _client = Supabase.instance.client;

  Future<List<Map<String,dynamic>>> getPlayers({String query='',int limit=50}) async {
    final term=query.trim();
    final rows=term.isNotEmpty
      ? await _client.from('players').select('id,player_name,photo_url,batting_style,bowling_style,player_role').ilike('player_name','%$term%').order('player_name').limit(limit)
      : await _client.from('players').select('id,player_name,photo_url,batting_style,bowling_style,player_role').order('player_name').limit(limit);
    return (rows as List).map((row)=>Map<String,dynamic>.from(row)).toList();
  }

  Future<List<Map<String,dynamic>>> getRecentlyUsedPlayersForTeam(String teamId,{int limit=10}) async {
    final matchRows=await _client.from('matches').select('id')
      .or('team_a_id.eq.$teamId,team_b_id.eq.$teamId')
      .order('created_at',ascending:false).limit(10);
    final matchIds=(matchRows as List).map((row)=>row['id'].toString()).toList();
    if(matchIds.isEmpty)return [];
    final eventRows=await _client.from('match_ball_events').select('striker_player_id,non_striker_player_id,bowler_player_id')
      .inFilter('match_id',matchIds).order('created_at',ascending:false).limit(120);
    final recentIds=<String>[],seen=<String>{};
    for(final event in eventRows as List){
      for(final field in ['striker_player_id','non_striker_player_id','bowler_player_id']){
        final id=(event[field]??'').toString();
        if(id.isNotEmpty && seen.add(id))recentIds.add(id);
        if(recentIds.length>=limit)break;
      }
      if(recentIds.length>=limit)break;
    }
    if(recentIds.isEmpty)return [];
    final playerRows=await _client.from('players').select('id,player_name,photo_url,batting_style,bowling_style,player_role').inFilter('id',recentIds);
    final byId={for(final row in playerRows as List)row['id'].toString():Map<String,dynamic>.from(row)};
    return recentIds.where((id)=>byId.containsKey(id)).map((id)=>byId[id]!).toList();
  }

  Future<List<Map<String, dynamic>>> getTeamSquad(String teamId) async {
    final rows = await _client.from('team_players')
        .select('player:players(id,player_name,photo_url,batting_style,bowling_style,player_role)')
        .eq('team_id', teamId).order('added_at');
    return (rows as List).map((row) => Map<String, dynamic>.from(row['player'] as Map)).toList();
  }

  Future<String> createPlayer({required String playerName, String? mobileNumber, String? battingStyle, String? bowlingStyle, String? playerRole, String? photoUrl}) async {
    final cleanName = playerName.trim();
    if (cleanName.isEmpty) throw ArgumentError('Player name is required.');
    final existing = await _client.from('players').select('id,player_name')
        .ilike('player_name', cleanName).limit(1).maybeSingle();
    if (existing != null) {
      throw StateError('A player with this name already exists. Search and select the saved player instead.');
    }
    final row = await _client.from('players').insert({
      'player_name': cleanName,
        'batting_style': battingStyle,
      'bowling_style': bowlingStyle,
      'player_role': playerRole,
      'photo_url': _blankToNull(photoUrl),
    }).select('id').single();
    final id = row['id'].toString();
    final contact = _blankToNull(mobileNumber);
    if (contact != null) {
      await _client.from('player_contacts').insert({'player_id': id, 'mobile_number': contact});
    }
    return id;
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
