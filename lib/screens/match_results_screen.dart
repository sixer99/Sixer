import 'package:flutter/material.dart';
import '../services/supabase_tournament_service.dart';
import '../services/supabase_match_service.dart';
import '../services/supabase_team_group_service.dart';
import 'public_match_details_screen.dart';
import 'live_scoring_screen.dart';
import 'reports_screen.dart';

class MatchResultsScreen extends StatefulWidget {
  final bool readOnly;
  const MatchResultsScreen({super.key, this.readOnly = false});

  @override
  State<MatchResultsScreen> createState() => _MatchResultsScreenState();
}

class _MatchResultsScreenState extends State<MatchResultsScreen> {
  final _tournamentsService = SupabaseTournamentService();
  final _matchesService = SupabaseMatchService();
  final _teamsService = SupabaseTeamGroupService();
  List<Map<String, dynamic>> _tournaments = [];
  String? _selectedTournament;
  List<Map<String, dynamic>> _matches = [];
  Map<String, String> _teamNames = {};
  final Map<String, Future<Map<String, Map<String, int>>>> _scoreFutures = {};
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    setState(() { _loading = true; _error = null; });
    try {
      final tournaments = await _tournamentsService.getTournaments();
      if (!mounted) return;
      setState(() {
        _tournaments = tournaments;
        _selectedTournament = tournaments.isEmpty
            ? null : (_selectedTournament ?? tournaments.first['tournamentId'].toString());
      });
      if (_selectedTournament != null) await _loadTournamentMatches(_selectedTournament!);
      else if (mounted) setState(() { _matches = []; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  Future<void> _loadTournamentMatches(String tournamentId) async {
    setState(() { _loading = true; _error = null; });
    try {
      final matches = await _matchesService.getMatches(tournamentId);
      final teams = await _teamsService.getTeams(tournamentId);
      if (!mounted) return;
      setState(() {
        // Match Results should list only finished matches; live and scheduled matches belong in their own views.
        _matches = matches.where((match) => match['is_friendly'] != true && ['completed', 'abandoned'].contains(match['status'])).toList();
        _scoreFutures.clear();
        _teamNames = {for (final team in teams) team['teamId'].toString(): team['teamName'].toString()};
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  Future<void> _editManOfTheMatch(Map<String, dynamic> match) async {
    final matchId=match['id'].toString();
    final inningsPerTeam=match['innings_per_team'] as int? ?? 1;
    final players=<String,String>{};
    void addPlayer(dynamic idValue,dynamic nameValue){
      final name=(nameValue??'').toString().trim();
      if(name.isEmpty)return;
      final id=idValue?.toString();
      final key=id==null || id.isEmpty || id=='null' ? 'name:$name' : id;
      players[key]=name;
    }
    for(var innings=1;innings<=inningsPerTeam*2;innings++){
      final events=await _matchesService.getBallEvents(matchId,innings,isSuperOver:false);
      for(final event in events){
        addPlayer(event['striker_player_id'],event['striker_name']);
        addPlayer(event['non_striker_player_id'],event['non_striker_name']);
        addPlayer(event['bowler_player_id'],event['bowler_name']);
      }
    }
    if(!mounted)return;
    if(players.isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('No player records are available for this match.')));return;}
    final currentId=match['motm_player_id']?.toString();
    final currentName=(match['motm_player_name']??'').toString();
    String? selectedKey=currentId!=null && players.containsKey(currentId)
      ? currentId
      : currentName.isNotEmpty ? players.keys.firstWhere((k)=>players[k]==currentName,orElse:()=> '__auto__') : '__auto__';
    final choice=await showDialog<String>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setDialogState)=>AlertDialog(
      title:const Text('Edit Man of the Match'),
      content:DropdownButtonFormField<String>(value:selectedKey,decoration:const InputDecoration(labelText:'MOTM Player'),
        items:[
          const DropdownMenuItem(value:'__auto__',child:Text('Auto / MVP points')),
          ...players.entries.map((entry)=>DropdownMenuItem(value:entry.key,child:Text(entry.value))),
        ],
        onChanged:(v)=>setDialogState(()=>selectedKey=v)),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,null),child:const Text('Cancel')),FilledButton(onPressed:selectedKey==null?null:()=>Navigator.pop(ctx,selectedKey),child:const Text('Save'))],
    )));
    if(choice==null || !mounted)return;
    final auto=choice=='__auto__';
    await _matchesService.updateManOfTheMatch(matchId,playerId:auto || choice.startsWith('name:')?null:choice,playerName:auto?'':players[choice]??'');
    if(mounted && _selectedTournament!=null)await _loadTournamentMatches(_selectedTournament!);
  }

  Future<Map<String, Map<String, int>>> _scoresForMatch(String matchId, int inningsPerTeam) async {
    final scores = <String, Map<String, int>>{};
    // Regular match innings only: Super Over data is isolated from normal score totals.
    for (var innings = 1; innings <= inningsPerTeam * 2; innings++) {
      final events = await _matchesService.getBallEvents(matchId, innings, isSuperOver: false);
      for (final event in events) {
        final teamId = event['batting_team_id'].toString();
        final score = scores.putIfAbsent(teamId, () => {'runs': 0, 'wickets': 0, 'balls': 0, 'superOverRuns': 0, 'superOverWickets': 0, 'superOverBattingFirst': 0, 'targetRuns': 0, 'isChasing': 0});
        score['runs'] = score['runs']! +
            (event['batter_runs'] as int? ?? 0) +
            (event['extra_runs'] as int? ?? 0) -
            (event['penalty_runs'] as int? ?? 0);
        if (event['is_wicket'] == true) score['wickets'] = score['wickets']! + 1;
        if (event['counts_as_legal_ball'] == true) score['balls'] = score['balls']! + 1;
      }
    }
    // Super Over totals are kept separately from regular stats. Scan round pairs
    // until one breaks the tie; a later round never overrides an earlier winner.
    for (var roundStart = 5; ; roundStart += 2) {
      final first = await _matchesService.getBallEvents(matchId, roundStart, isSuperOver: true);
      final second = await _matchesService.getBallEvents(matchId, roundStart + 1, isSuperOver: true);
      if (first.isEmpty || second.isEmpty) break;
      int roundScore(List<Map<String, dynamic>> events) => events.fold<int>(
          0, (sum, event) => sum + (event['batter_runs'] as int? ?? 0) +
              (event['extra_runs'] as int? ?? 0) - (event['penalty_runs'] as int? ?? 0));
      final firstTeam = first.first['batting_team_id'].toString();
      final secondTeam = second.first['batting_team_id'].toString();
      final firstRuns = roundScore(first);
      final secondRuns = roundScore(second);
      final firstWickets=first.where((e)=>e['is_wicket']==true).length;
      final secondWickets=second.where((e)=>e['is_wicket']==true).length;
      for (final id in [firstTeam, secondTeam]) {
        final score = scores.putIfAbsent(id, () => {'runs': 0, 'wickets': 0, 'balls': 0, 'superOverRuns': 0, 'targetRuns': 0, 'isChasing': 0});
        score['superOverRuns'] = 0;
      }
      scores[firstTeam]!['superOverRuns'] = firstRuns;
      scores[firstTeam]!['superOverWickets'] = firstWickets;
      scores[firstTeam]!['superOverBattingFirst'] = 1;
      scores[secondTeam]!['superOverRuns'] = secondRuns;
      scores[secondTeam]!['superOverWickets'] = secondWickets;
      scores[secondTeam]!['superOverBattingFirst'] = 0;
      if (firstRuns != secondRuns) break;
    }
    if(inningsPerTeam==1){
      final correctedTarget=await _matchesService.getTargetCorrection(matchId,2);
      if(correctedTarget!=null){
        final secondEvents=await _matchesService.getBallEvents(matchId,2,isSuperOver:false);
        if(secondEvents.isNotEmpty){
          final chasingId=secondEvents.first['batting_team_id'].toString();
          final otherId=scores.keys.firstWhere((id)=>id!=chasingId && !id.startsWith('__'),orElse:()=> '');
          if(chasingId.isNotEmpty && otherId.isNotEmpty){
            scores[chasingId]!['targetRuns']=correctedTarget;scores[chasingId]!['isChasing']=1;
            scores[otherId]!['targetRuns']=correctedTarget;scores[otherId]!['isChasing']=0;
          }
        }
      }
    }
    return scores;
  }

  String _resultLabel(
    Map<String, Map<String, int>> scores,
    String teamAId,
    String teamBId,
    String teamAName,
    String teamBName, {
    int wicketsLimit = 10,
    int inningsPerTeam = 1,
    String? battingFirstTeamId,
  }) {
    final teamARuns = scores[teamAId]?['runs'] ?? 0;
    final teamBRuns = scores[teamBId]?['runs'] ?? 0;
    final correctedTarget=scores[teamAId]?['targetRuns']??0;
    if(correctedTarget>0){
      final teamAChasing=scores[teamAId]?['isChasing']==1;
      final chasingId=teamAChasing?teamAId:teamBId;
      final opponentId=teamAChasing?teamBId:teamAId;
      final chasingRuns=scores[chasingId]?['runs']??0;
      if(chasingRuns==correctedTarget-1){
        final aSuper=scores[teamAId]?['superOverRuns']??0,bSuper=scores[teamBId]?['superOverRuns']??0;
        if(aSuper==bSuper)return 'Match tied (Super Over tied or not played)';
        final superWinnerId=aSuper>bSuper?teamAId:teamBId;
        final superWinnerName=superWinnerId==teamAId?teamAName:teamBName;
        final winnerBattedFirst=scores[superWinnerId]?['superOverBattingFirst']==1;
        if(winnerBattedFirst)return '$superWinnerName won in the Super Over by ${(aSuper-bSuper).abs()} runs';
        final superWickets=scores[superWinnerId]?['superOverWickets']??0;
        return '$superWinnerName won in the Super Over by ${2-superWickets} wickets';
      }
      final winnerId=chasingRuns>=correctedTarget?chasingId:opponentId;
      final winnerName=winnerId==teamAId?teamAName:teamBName;
      if(winnerId==chasingId){
        final wicketsLost=scores[chasingId]?['wickets']??0;
        final wicketsLeft=wicketsLimit-wicketsLost;
        return '$winnerName won by $wicketsLeft wickets (corrected target)';
      }
      return '$winnerName won by ${correctedTarget-chasingRuns} runs (corrected target)';
    }
    if (teamARuns == teamBRuns) {
      final aSuper = scores[teamAId]?['superOverRuns'] ?? 0;
      final bSuper = scores[teamBId]?['superOverRuns'] ?? 0;
      if (aSuper == bSuper) return 'Match tied (Super Over tied or not played)';
      final winnerId=aSuper>bSuper?teamAId:teamBId;
      final winnerName=winnerId==teamAId?teamAName:teamBName;
      final winnerBattedFirst=scores[winnerId]?['superOverBattingFirst']==1;
      if(winnerBattedFirst){final margin=(aSuper-bSuper).abs();return '$winnerName won in the Super Over by $margin runs';}
      final wicketsLost=scores[winnerId]?['superOverWickets']??0;
      return '$winnerName won in the Super Over by ${2-wicketsLost} wickets';
    }
    final winnerId=teamARuns>teamBRuns?teamAId:teamBId;
    final winnerName=winnerId==teamAId?teamAName:teamBName;
    final margin=(teamARuns-teamBRuns).abs();
    final firstId=battingFirstTeamId??teamAId;
    final chasingId=firstId==teamAId?teamBId:teamAId;
    if(inningsPerTeam==1 && winnerId==chasingId){final wicketsLost=scores[winnerId]?['wickets']??0;return '$winnerName won by ${wicketsLimit-wicketsLost} wickets';}
    return '$winnerName won by $margin runs';
  }

  String _overs(int balls) => '${balls ~/ 6}.${balls % 6}';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Match Results'),
        backgroundColor: const Color(0xFF087F5B),
        foregroundColor: Colors.white,
        actions: [
          IconButton(tooltip:'Reports & Downloads',icon:const Icon(Icons.analytics),onPressed:_selectedTournament==null?null:(){
            final tournament=_tournaments.firstWhere((t)=>t['tournamentId'].toString()==_selectedTournament);
            Navigator.push(context,MaterialPageRoute(builder:(_)=>ReportsScreen(
              tournamentId:_selectedTournament!,tournamentName:tournament['tournamentName'].toString(),
            )));
          }),
          IconButton(icon: const Icon(Icons.refresh), onPressed: _initialize),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text('Unable to load results.\n$_error', textAlign: TextAlign.center)))
              : _tournaments.isEmpty
                  ? const Center(child: Text('Create a tournament first to view match scores.'))
                  : Column(children: [
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: DropdownButtonFormField<String>(
                          value: _selectedTournament,
                          decoration: const InputDecoration(labelText: 'Tournament', border: OutlineInputBorder()),
                          items: _tournaments.map((t) => DropdownMenuItem<String>(
                            value: t['tournamentId'].toString(),
                            child: Text(t['tournamentName'].toString()),
                          )).toList(),
                          onChanged: (value) {
                            if (value == null) return;
                            setState(() => _selectedTournament = value);
                            _loadTournamentMatches(value);
                          },
                        ),
                      ),
                      Expanded(
                        child: _matches.isEmpty
                            ? const Center(child: Text('No completed matches found for this tournament.'))
                            : ListView.builder(
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                itemCount: _matches.length,
                                itemBuilder: (context, index) {
                                  final match = _matches[index];
                                  final matchId = match['id'].toString();
                                  final teamAId = match['team_a_id'].toString();
                                  final teamBId = match['team_b_id'].toString();
                                  final teamAName = _teamNames[teamAId] ?? 'Team A';
                                  final teamBName = _teamNames[teamBId] ?? 'Team B';
                                  final inningsPerTeam = match['innings_per_team'] as int? ?? 1;
                                  final isAbandoned = match['status'] == 'abandoned';
                                  final isWalkover = match['result_type'] == 'walkover';
                                  final walkoverWinnerId=match['walkover_winner_team_id']?.toString();
                                  final scoreFuture = isAbandoned ? null : _scoreFutures.putIfAbsent(matchId, () => _scoresForMatch(matchId, inningsPerTeam));
                                  return Card(
                                    margin: const EdgeInsets.only(bottom: 12),
                                    child: Padding(
                                      padding: const EdgeInsets.all(14),
                                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                        Text((match['match_name'] ?? match['match_format'] ?? 'Match').toString(),
                                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
                                        const SizedBox(height: 6),
                                        Text('Status: ${match['status']}  •  ${match['match_format']}'),
                                        if (isAbandoned) const Padding(padding: EdgeInsets.only(top: 8), child: Text('No Result — match abandoned', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.orange))),
                                        const Divider(),
                                        if (!isAbandoned && isWalkover) Text(walkoverWinnerId==teamAId?'$teamAName • W/O Winner':'$teamAName • Walkover opponent',style:const TextStyle(fontSize:16,fontWeight:FontWeight.w600)),
                                        if (!isAbandoned && !isWalkover) FutureBuilder<Map<String, Map<String, int>>>(
                                          future: scoreFuture,
                                          builder: (context, snapshot) => Text(
                                            '$teamAName  ${snapshot.hasData ? '${snapshot.data![teamAId]?['runs'] ?? 0}/${snapshot.data![teamAId]?['wickets'] ?? 0}  (${_overs(snapshot.data![teamAId]?['balls'] ?? 0)})' : 'Loading score…'}',
                                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                                        ),
                                        const SizedBox(height: 5),
                                        if (!isAbandoned && isWalkover) Text(walkoverWinnerId==teamBId?'$teamBName • W/O Winner':'$teamBName • Walkover opponent',style:const TextStyle(fontSize:16,fontWeight:FontWeight.w600)),
                                        if (!isAbandoned && !isWalkover) FutureBuilder<Map<String, Map<String, int>>>(
                                          future: scoreFuture,
                                          builder: (context, snapshot) => Text(
                                            '$teamBName  ${snapshot.hasData ? '${snapshot.data![teamBId]?['runs'] ?? 0}/${snapshot.data![teamBId]?['wickets'] ?? 0}  (${_overs(snapshot.data![teamBId]?['balls'] ?? 0)})' : 'Loading score…'}',
                                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                                        ),
                                        const SizedBox(height: 8),
                                        FutureBuilder<Map<String, Map<String, int>>>(
                                          future: scoreFuture,
                                          builder: (context, snapshot) => snapshot.hasData
                                              ? Text(
                                                  isWalkover ? '${walkoverWinnerId==teamAId?teamAName:teamBName} won by Walkover (W/O)' : _resultLabel(snapshot.data!, teamAId, teamBId, teamAName, teamBName, wicketsLimit: match['wickets_limit'] as int? ?? 10, inningsPerTeam: match['innings_per_team'] as int? ?? 1, battingFirstTeamId: match['batting_first_team_id']?.toString()),
                                                  style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF087F5B)),
                                                )
                                              : const Text('Calculating match result…'),
                                        ),
                                        const SizedBox(height: 8),
                                        Wrap(spacing: 8, runSpacing: 8, children: [
                                          if (!isWalkover) OutlinedButton.icon(
                                            icon: const Icon(Icons.scoreboard),
                                            label: const Text('View Complete Scorecard'),
                                            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PublicMatchDetailsScreen(
                                              matchId: matchId,
                                              teamAId: teamAId,
                                              teamBId: teamBId,
                                              teamAName: teamAName,
                                              teamBName: teamBName,
                                              matchFormat: (match['match_format'] ?? 'Other').toString(),
                                              matchStatus: (match['status'] ?? 'completed').toString(),
                                              oversLimit: match['overs_per_innings'] as int? ?? 10,
                                              inningsPerTeam: inningsPerTeam,
                                            ))),
                                          ),
                                          if (!widget.readOnly && !isAbandoned && !isWalkover)
                                            OutlinedButton.icon(
                                              icon: const Icon(Icons.emoji_events),
                                              label: const Text('Edit MOTM'),
                                              onPressed: () => _editManOfTheMatch(match),
                                            ),
                                          if (!widget.readOnly && !isWalkover)
                                            OutlinedButton.icon(
                                              icon: const Icon(Icons.edit_note),
                                              label: const Text('Edit Scoring / Result'),
                                              onPressed: () async {
                                                var editInnings = 1;
                                                var editIsSuperOver = false;
                                                Map<String, dynamic>? lastEvent;
                                                for (var n = 1; n <= inningsPerTeam * 2; n++) {
                                                  final events = await _matchesService.getBallEvents(matchId, n, isSuperOver: false);
                                                  if (events.isNotEmpty) { editInnings = n; lastEvent = events.last; }
                                                }
                                                for (var n = 5; ; n++) {
                                                  final events = await _matchesService.getBallEvents(matchId, n, isSuperOver: true);
                                                  if (events.isEmpty) break;
                                                  editInnings = n; editIsSuperOver = true; lastEvent = events.last;
                                                }
                                                final persistedInnings=match['current_innings'] as int?;
                                                if(persistedInnings!=null){
                                                  editInnings=persistedInnings;
                                                  editIsSuperOver=match['current_is_super_over']==true;
                                                  final currentEvents=await _matchesService.getBallEvents(matchId,editInnings,isSuperOver:editIsSuperOver);
                                                  lastEvent=currentEvents.isEmpty?null:currentEvents.last;
                                                }
                                                final tossWinner = match['toss_winner_team_id']?.toString();
                                                final tossDecision = (match['toss_decision'] ?? 'bat').toString();
                                                final battingFirstId=match['batting_first_team_id']?.toString();
                                                final defaultTeamABatting=battingFirstId!=null?battingFirstId==teamAId:(tossWinner==teamAId&&tossDecision=='bat')||(tossWinner==teamBId&&tossDecision=='bowl');
                                                final firstId=battingFirstId??(defaultTeamABatting?teamAId:teamBId);
                                                var teamABatting=lastEvent==null?defaultTeamABatting:lastEvent['batting_team_id']?.toString()==teamAId;
                                                if(lastEvent==null && editIsSuperOver){final firstSuperId=match['super_over_first_batting_team_id']?.toString()??teamBId;final round=((editInnings-5)~/2)+1;final firstTeamThisRound=round.isOdd?firstSuperId:(firstSuperId==teamAId?teamBId:teamAId);teamABatting=editInnings.isOdd?firstTeamThisRound==teamAId:firstTeamThisRound!=teamAId;}
                                                else if(lastEvent==null){teamABatting=editInnings.isOdd?firstId==teamAId:firstId!=teamAId;}
                                                if (!mounted) return;
                                                await Navigator.push(context, MaterialPageRoute(builder: (_) => LiveScoringScreen(
                                                  matchId: matchId,
                                                  teamAId: teamAId,
                                                  teamBId: teamBId,
                                                  teamAName: teamAName,
                                                  teamBName: teamBName,
                                                  oversLimit: match['overs_per_innings'] as int? ?? 10,
                                                  inningsPerTeam: inningsPerTeam,
                                                  matchFormat: (match['match_format']??'Other').toString(),
                                                  wicketsLimit: match['wickets_limit'] as int? ?? 10,
                                                  superBallEnabled: match['super_ball_enabled'] == true,
                                                  outPenaltyEnabled: match['out_penalty_enabled'] == true,
                                                  initialTeamABatting: teamABatting,
                                                  initialInnings: editInnings,
                                                  initialIsSuperOver: editIsSuperOver,
                                                  superOverFirstBattingTeamId: match['super_over_first_batting_team_id']?.toString(),
                                                  initialInningsCompleted: match['current_innings_completed'] == true,
                                                )));
                                                if (mounted && _selectedTournament != null) await _loadTournamentMatches(_selectedTournament!);
                                              },
                                            ),
                                        ]),
                                      ]),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ]),
    );
  }
}
