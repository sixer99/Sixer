import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseTeamGroupService {
  final SupabaseClient _client = Supabase.instance.client;

  Future<List<Map<String, dynamic>>> getTeams(String tournamentId) async {
    final rows = await _client.from('teams')
        .select('id,team_name,short_name,logo_url')
        .eq('tournament_id', tournamentId)
        .order('team_name');
    return (rows as List).map((row) => {
      'teamId': row['id'].toString(),
      'teamName': row['team_name'] ?? 'Unnamed Team',
      'shortName': row['short_name'] ?? '',
      'logoUrl': row['logo_url'] ?? '',
    }).toList();
  }

  Future<String> addTeam({required String tournamentId, required String teamName, required String shortName, String logoUrl = ''}) async {
    final row = await _client.from('teams').insert({
      'tournament_id': tournamentId, 'team_name': teamName,
      'short_name': shortName.toUpperCase(), 'logo_url': logoUrl,
    }).select('id').single();
    return row['id'].toString();
  }

  Future<void> updateTeam({required String teamId, required String teamName, required String shortName}) async {
    await _client.from('teams').update({'team_name': teamName, 'short_name': shortName.toUpperCase()}).eq('id', teamId);
  }

  Future<void> updateTeamLogo(String teamId, String logoUrl) async {
    await _client.from('teams').update({'logo_url': logoUrl}).eq('id', teamId);
  }

  Future<void> deleteTeam(String teamId) async {
    await _client.from('teams').delete().eq('id', teamId);
  }

  Future<List<Map<String, dynamic>>> getGroups(String tournamentId) async {
    final rows = await _client.from('tournament_groups').select('id,group_name').eq('tournament_id', tournamentId).order('group_name');
    final result = <Map<String, dynamic>>[];
    for (final row in rows as List) {
      final members = await _client.from('group_team_members').select('team_id').eq('group_id', row['id']);
      result.add({'groupId': row['id'].toString(), 'groupName': row['group_name'] ?? 'Unnamed Group', 'teamIds': (members as List).map((m) => m['team_id'].toString()).toList()});
    }
    return result;
  }

  Future<void> createGroup({required String tournamentId, required String groupName, required List<String> teamIds}) async {
    final row = await _client.from('tournament_groups').insert({'tournament_id': tournamentId, 'group_name': groupName}).select('id').single();
    final groupId = row['id'].toString();
    if (teamIds.isNotEmpty) {
      await _client.from('group_team_members').insert(teamIds.map((teamId) => {'group_id': groupId, 'team_id': teamId}).toList());
    }
  }

  Future<void> updateGroup({required String groupId, required String groupName, required List<String> teamIds}) async {
    await _client.from('tournament_groups').update({'group_name': groupName}).eq('id', groupId);
    await _client.from('group_team_members').delete().eq('group_id', groupId);
    if (teamIds.isNotEmpty) {
      await _client.from('group_team_members').insert(teamIds.map((teamId) => {'group_id': groupId, 'team_id': teamId}).toList());
    }
  }

  Future<void> deleteGroup(String groupId) async {
    await _client.from('tournament_groups').delete().eq('id', groupId);
  }
}
