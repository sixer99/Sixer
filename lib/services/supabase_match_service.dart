import 'package:supabase_flutter/supabase_flutter.dart';

/// Supabase data access for Sixer match setup and ball-by-ball scoring.
class SupabaseMatchService {
  final SupabaseClient _client = Supabase.instance.client;

  Future<List<Map<String, dynamic>>> getMatches(String tournamentId) async {
    final rows = await _client
        .from('matches')
        .select('id, tournament_id, team_a_id, team_b_id, match_name, match_format, overs_per_innings, innings_per_team, status, match_stage, is_friendly, match_date, venue, toss_winner_team_id, toss_decision, batting_first_team_id, wickets_limit, super_ball_enabled, out_penalty_enabled, motm_player_id, motm_player_name, result_type, walkover_winner_team_id, current_innings, current_is_super_over, current_innings_completed, super_over_first_batting_team_id, current_striker_player_id,current_striker_name,current_non_striker_player_id,current_non_striker_name,current_bowler_player_id,current_bowler_name,innings_start_striker_player_id,innings_start_striker_name,innings_start_non_striker_player_id,innings_start_non_striker_name,innings_start_bowler_player_id,innings_start_bowler_name, created_at')
        .eq('tournament_id', tournamentId)
        .order('created_at', ascending: false);
    return (rows as List).map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<void> markWalkover(String matchId,String winnerTeamId) async {
    final rows=await _client.from('matches').update({
      'status':'completed','result_type':'walkover','walkover_winner_team_id':winnerTeamId,
      'updated_at':DateTime.now().toUtc().toIso8601String(),
    }).eq('id',matchId).eq('status','scheduled').select('id');
    if((rows as List).isEmpty)throw StateError('This match is no longer scheduled.');
  }

  Future<void> cancelScheduledMatch(String matchId) async {
    final rows=await _client.from('matches').update({
      'status': 'abandoned',
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', matchId).eq('status', 'scheduled').select('id');
    if((rows as List).isEmpty)throw StateError('This match is no longer scheduled.');
  }

  Future<Map<String, dynamic>> getMatch(String matchId) async {
    final row = await _client.from('matches')
        .select('id,status,match_format,overs_per_innings,innings_per_team,wickets_limit,batting_first_team_id,motm_player_id,motm_player_name,result_type,walkover_winner_team_id,current_innings,current_is_super_over,current_innings_completed,super_over_first_batting_team_id,current_striker_player_id,current_striker_name,current_non_striker_player_id,current_non_striker_name,current_bowler_player_id,current_bowler_name,innings_start_striker_player_id,innings_start_striker_name,innings_start_non_striker_player_id,innings_start_non_striker_name,innings_start_bowler_player_id,innings_start_bowler_name,toss_winner_team_id,toss_decision,super_ball_enabled,out_penalty_enabled')
        .eq('id', matchId).single();
    return Map<String, dynamic>.from(row);
  }

  Future<void> updateManOfTheMatch(String matchId, {String? playerId, required String playerName}) async {
    await _client.from('matches').update({
      'motm_player_id': playerId,
      'motm_player_name': playerName,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', matchId);
  }

  Future<int?> getTargetCorrection(String matchId,int inningsNumber) async {
    final row=await _client.from('match_target_corrections').select('target_runs')
      .eq('match_id',matchId).eq('innings_number',inningsNumber).maybeSingle();
    return row==null?null:row['target_runs'] as int?;
  }

  Future<void> saveTargetCorrection(String matchId,int inningsNumber,int targetRuns) async {
    await _client.from('match_target_corrections').upsert({
      'match_id':matchId,'innings_number':inningsNumber,'target_runs':targetRuns,
      'reason':'Old Scoring Mistake','updated_at':DateTime.now().toUtc().toIso8601String(),
    },onConflict:'match_id,innings_number');
  }

  Future<void> updateCurrentPlayers(String matchId,{
    String? strikerPlayerId,String? strikerName,String? nonStrikerPlayerId,String? nonStrikerName,String? bowlerPlayerId,String? bowlerName,
    bool saveAsOpening=false,bool clearOpening=false,int? inningsNumber,bool? isSuperOver,
  }) async {
    final values=<String,dynamic>{
      'current_striker_player_id':strikerPlayerId,'current_striker_name':strikerName,
      'current_non_striker_player_id':nonStrikerPlayerId,'current_non_striker_name':nonStrikerName,
      'current_bowler_player_id':bowlerPlayerId,'current_bowler_name':bowlerName,
      'updated_at':DateTime.now().toUtc().toIso8601String(),
    };
    if(saveAsOpening){
      values['innings_start_striker_player_id']=strikerPlayerId;values['innings_start_striker_name']=strikerName;
      values['innings_start_non_striker_player_id']=nonStrikerPlayerId;values['innings_start_non_striker_name']=nonStrikerName;
      values['innings_start_bowler_player_id']=bowlerPlayerId;values['innings_start_bowler_name']=bowlerName;
    }
    if(clearOpening){
      values['innings_start_striker_player_id']=null;values['innings_start_striker_name']=null;
      values['innings_start_non_striker_player_id']=null;values['innings_start_non_striker_name']=null;
      values['innings_start_bowler_player_id']=null;values['innings_start_bowler_name']=null;
    }
    await _client.from('matches').update(values).eq('id',matchId);
    if(saveAsOpening&&inningsNumber!=null&&isSuperOver!=null){
      await _client.from('match_innings_lineups').upsert({
        'match_id':matchId,'innings_number':inningsNumber,'is_super_over':isSuperOver,
        'striker_player_id':strikerPlayerId,'striker_name':strikerName,
        'non_striker_player_id':nonStrikerPlayerId,'non_striker_name':nonStrikerName,
        'bowler_player_id':bowlerPlayerId,'bowler_name':bowlerName,
        'updated_at':DateTime.now().toUtc().toIso8601String(),
      },onConflict:'match_id,innings_number,is_super_over');
    }
  }

  Future<Map<String,dynamic>?> getInningsLineup(String matchId,int inningsNumber,{bool isSuperOver=false}) async {
    final row=await _client.from('match_innings_lineups').select('*').eq('match_id',matchId).eq('innings_number',inningsNumber).eq('is_super_over',isSuperOver).maybeSingle();
    return row==null?null:Map<String,dynamic>.from(row);
  }

  Future<void> updateBallEventAfterState(String eventId,{
    String? strikerPlayerId,String? strikerName,String? nonStrikerPlayerId,String? nonStrikerName,String? bowlerPlayerId,String? bowlerName,
  }) async {
    await _client.from('match_ball_events').update({
      'striker_player_id_after':strikerPlayerId,'striker_name_after':strikerName,
      'non_striker_player_id_after':nonStrikerPlayerId,'non_striker_name_after':nonStrikerName,
      'bowler_player_id_after':bowlerPlayerId,'bowler_name_after':bowlerName,
    }).eq('id',eventId);
  }

  Future<void> updateCurrentInnings(String matchId,int inningsNumber,bool isSuperOver,{bool inningsCompleted=false,String? superOverFirstBattingTeamId,bool clearSuperOverFirstBattingTeamId=false,bool clearPlayers=false}) async {
    final values=<String,dynamic>{
      'current_innings':inningsNumber,'current_is_super_over':isSuperOver,'current_innings_completed':inningsCompleted,
      'updated_at':DateTime.now().toUtc().toIso8601String(),
    };
    if(superOverFirstBattingTeamId!=null)values['super_over_first_batting_team_id']=superOverFirstBattingTeamId;
    if(clearSuperOverFirstBattingTeamId)values['super_over_first_batting_team_id']=null;
    if(clearPlayers){for(final field in ['current_striker_player_id','current_striker_name','current_non_striker_player_id','current_non_striker_name','current_bowler_player_id','current_bowler_name','innings_start_striker_player_id','innings_start_striker_name','innings_start_non_striker_player_id','innings_start_non_striker_name','innings_start_bowler_player_id','innings_start_bowler_name'])values[field]=null;}
    await _client.from('matches').update(values).eq('id',matchId);
  }

  Future<void> updateMatchSettings(String matchId,{required String format,required int oversPerInnings,required int wicketsLimit}) async {
    await _client.from('matches').update({
      'match_format':format,'overs_per_innings':oversPerInnings,'wickets_limit':wicketsLimit,
      'updated_at':DateTime.now().toUtc().toIso8601String(),
    }).eq('id',matchId);
  }

  Future<void> updateTossCorrection(String matchId,{required String tossWinnerTeamId,required String tossDecision,required String battingFirstTeamId}) async {
    await _client.from('matches').update({
      'toss_winner_team_id':tossWinnerTeamId,'toss_decision':tossDecision,'batting_first_team_id':battingFirstTeamId,
      'updated_at':DateTime.now().toUtc().toIso8601String(),
    }).eq('id',matchId);
  }

  Future<String> createMatch({
    required String tournamentId,
    required String teamAId,
    required String teamBId,
    required String format,
    required int oversPerInnings,
    required int inningsPerTeam,
    String matchName = '',
    bool superBallEnabled = false,
    bool outPenaltyEnabled = false,
    String matchStage = 'Group',
    String? tossWinnerTeamId,
    String? tossDecision,
    String? battingFirstTeamId,
    int wicketsLimit = 10,
    bool isFriendly = false,
    DateTime? matchDate,
    String venue = '',
  }) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      throw StateError('Please sign in before creating a match.');
    }
    final row = await _client.from('matches').insert({
      'user_id': userId,
      'tournament_id': tournamentId,
      'team_a_id': teamAId,
      'team_b_id': teamBId,
      'match_name': matchName.trim().isEmpty ? null : matchName.trim(),
      'match_format': format,
      'match_stage': matchStage,
      'is_friendly': isFriendly,
      'match_date': matchDate?.toIso8601String().split('T').first,
      'venue': venue.trim().isEmpty ? null : venue.trim(),
      'overs_per_innings': oversPerInnings,
      'innings_per_team': inningsPerTeam,
      'super_ball_enabled': superBallEnabled,
      'out_penalty_enabled': outPenaltyEnabled,
      'toss_winner_team_id': tossWinnerTeamId,
      'toss_decision': tossDecision,
      'batting_first_team_id': battingFirstTeamId,
      'wickets_limit': wicketsLimit,
      'current_innings': 1,
      'current_is_super_over': false,
      'super_over_first_batting_team_id': null,
    }).select('id').single();
    return row['id'].toString();
  }

  Future<void> updateMatchStatus(String matchId, String status) async {
    const allowed = {'scheduled', 'live', 'completed', 'abandoned'};
    if (!allowed.contains(status)) {
      throw ArgumentError.value(status, 'status', 'Unsupported match status');
    }
    await _client.from('matches').update({
      'status': status,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', matchId);
  }

  Future<List<Map<String,dynamic>>> getAllBallEvents(String matchId) async {
    final rows=await _client.from('match_ball_events').select('*').eq('match_id',matchId).order('created_at',ascending:true);
    return (rows as List).map((row)=>Map<String,dynamic>.from(row)).toList();
  }

  Future<List<Map<String, dynamic>>> getBallEvents(String matchId, int inningsNumber, {bool isSuperOver = false}) async {
    final rows = await _client
        .from('match_ball_events')
        .select()
        .eq('match_id', matchId)
         .eq('innings_number', inningsNumber)
        .eq('is_super_over', isSuperOver)
        .order('created_at', ascending: true)
        // UUID ID provides deterministic tie-breaking when timestamps match.
        .order('id', ascending: true);
    return (rows as List).map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<String> addBallEvent({
    required String matchId,
    required int inningsNumber,
    required String battingTeamId,
    required String bowlingTeamId,
    required int overNumber,
    required int ballNumber,
    required String strikerName,
    required String nonStrikerName,
    required String bowlerName,
    int batterRuns = 0,
    String extraType = 'none',
    int extraRuns = 0,
    bool isWicket = false,
    String? wicketType,
    bool isSuperBall = false,
    bool isSuperOver = false,
    int penaltyRuns = 0,
    String? note,
    String? strikerPlayerId,
    String? nonStrikerPlayerId,
    String? bowlerPlayerId,
    String? dismissedBatterPlayerId,
    String? dismissedBatterName,
    String? fielderPlayerId,
    String? fielderName,
    String? fielder2PlayerId,
    String? fielder2Name,
    String? wicketkeeperPlayerId,
    String? wicketkeeperName,
    bool? countsAsLegalBall,
  }) async {
    final row = await _client.from('match_ball_events').insert({
      'match_id': matchId,
      'innings_number': inningsNumber,
      'batting_team_id': battingTeamId,
      'bowling_team_id': bowlingTeamId,
      'over_number': overNumber,
      'ball_number': ballNumber,
      'striker_name': strikerName.trim(),
      'non_striker_name': nonStrikerName.trim(),
      'bowler_name': bowlerName.trim(),
      'batter_runs': batterRuns,
      'extra_type': extraType,
      'extra_runs': extraRuns,
      'is_wicket': isWicket,
      'wicket_type': wicketType,
      'is_super_ball': isSuperBall,
      'is_super_over': isSuperOver,
      'penalty_runs': penaltyRuns,
      'note': note,
      'striker_player_id': strikerPlayerId,
      'non_striker_player_id': nonStrikerPlayerId,
      'bowler_player_id': bowlerPlayerId,
      'dismissed_batter_player_id': dismissedBatterPlayerId,
      'dismissed_batter_name': dismissedBatterName,
      'fielder_player_id': fielderPlayerId,
      'fielder_name': fielderName,
      'fielder2_player_id': fielder2PlayerId,
      'fielder2_name': fielder2Name,
      'wicketkeeper_player_id': wicketkeeperPlayerId,
      'wicketkeeper_name': wicketkeeperName,
      'counts_as_legal_ball': countsAsLegalBall ?? !['wide','no_ball'].contains(extraType),
    }).select('id').single();
    try {
      await updateMatchStatus(matchId, 'live');
    } catch (_) {
      // The ball event is saved; status refresh is best-effort to avoid a false scoring error.
    }
    return row['id'].toString();
  }

  Future<void> deleteBallEvent(String eventId) async {
    await _client.from('match_ball_events').delete().eq('id', eventId);
  }
}