import 'package:flutter/material.dart';
import '../services/supabase_tournament_service.dart';
import '../services/supabase_match_service.dart';
import '../services/supabase_team_group_service.dart';
import 'live_scoring_screen.dart';
import 'public_match_details_screen.dart';

class LiveMatchesScreen extends StatefulWidget {
  final bool readOnly;

  const LiveMatchesScreen({super.key, this.readOnly = false});

  @override
  State<LiveMatchesScreen> createState() => _LiveMatchesScreenState();
}

class _LiveMatchesScreenState extends State<LiveMatchesScreen> {
  final _tournamentService = SupabaseTournamentService();
  final _matchService = SupabaseMatchService();
  final _teamService = SupabaseTeamGroupService();
  List<Map<String, dynamic>> _tournaments = [];
  List<Map<String, dynamic>> _matches = [];
  Map<String, String> _teamNames = {};
  String? _selectedTournament;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final tournaments = await _tournamentService.getTournaments();
      if (!mounted) return;
      _tournaments = tournaments;
      _selectedTournament ??= tournaments.isEmpty ? null : tournaments.first['tournamentId'].toString();
      if (_selectedTournament == null) {
        setState(() { _matches = []; _loading = false; });
        return;
      }
      final matches = await _matchService.getMatches(_selectedTournament!);
      final teams = await _teamService.getTeams(_selectedTournament!);
      if (!mounted) return;
      setState(() {
        _matches = matches.where((m) => m['status'] == 'live' || m['status'] == 'scheduled').toList();
        _teamNames = {for (final t in teams) t['teamId'].toString(): t['teamName'].toString()};
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  Future<void> _setWalkover(Map<String,dynamic> match) async {
    final teamAId=match['team_a_id'].toString(),teamBId=match['team_b_id'].toString();
    final teamAName=_teamNames[teamAId]??'Team A',teamBName=_teamNames[teamBId]??'Team B';
    final winner=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Record Walkover'),
      content:const Text('Choose the walkover winner. The winner receives 2 points; the absent team receives 0. No player statistics or NRR are recorded.'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,null),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,teamAId),child:Text('$teamAName • W/O')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,teamBId),child:Text('$teamBName • W/O')),
      ],
    ));
    if(winner==null||!mounted)return;
    try{
      await _matchService.markWalkover(match['id'].toString(),winner);
      if(!mounted)return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Walkover recorded. Winner: 2 points, opponent: 0.'),backgroundColor:Colors.green));
      await _load();
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not record walkover: $e'),backgroundColor:Colors.red));}
  }

  Future<void> _cancelScheduledMatch(Map<String,dynamic> match) async {
    final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Cancel scheduled match?'),
      content:Text('Cancel ${_teamNames[match['team_a_id'].toString()]??'Team A'} vs ${_teamNames[match['team_b_id'].toString()]??'Team B'}? The match will be marked No Result and each team will receive 1 point.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Keep Match')),TextButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Cancel Match',style:TextStyle(color:Colors.red)))],
    ));
    if(confirmed!=true || !mounted)return;
    try{
      await _matchService.cancelScheduledMatch(match['id'].toString());
      if(!mounted)return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Match cancelled; points will be divided 1/1.'),backgroundColor:Colors.green));
      await _load();
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Could not cancel match: $e'),backgroundColor:Colors.red));}
  }

  Future<void> _openMatch(Map<String, dynamic> match) async {
    final teamAId = match['team_a_id'].toString();
    final teamBId = match['team_b_id'].toString();
    final inningsPerTeam=match['innings_per_team'] as int? ?? 1;
    final oversLimit=match['overs_per_innings'] as int? ?? 10;
    if (widget.readOnly) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => PublicMatchDetailsScreen(
        matchId: match['id'].toString(),
        teamAId: teamAId,
        teamBId: teamBId,
        teamAName: _teamNames[teamAId] ?? 'Team A',
        teamBName: _teamNames[teamBId] ?? 'Team B',
        matchFormat: (match['match_format'] ?? 'Other').toString(),
        matchStatus: (match['status'] ?? 'scheduled').toString(),
        oversLimit: oversLimit,
        inningsPerTeam: inningsPerTeam,
      )));
      if (mounted) _load();
      return;
    }
    final maxRegularInnings=inningsPerTeam*2;
    final tossWinner=match['toss_winner_team_id']?.toString();
    final tossDecision=(match['toss_decision']??'bat').toString();
    final battingFirstId=match['batting_first_team_id']?.toString();
    var initialTeamABatting=battingFirstId!=null?battingFirstId==teamAId:(tossWinner==teamAId&&tossDecision=='bat')||(tossWinner==teamBId&&tossDecision=='bowl');
    var initialInnings=1;
    var initialIsSuperOver=false;
    Map<String,dynamic>? lastEvent;
    for(var innings=1;innings<=maxRegularInnings;innings++){
      final events=await _matchService.getBallEvents(match['id'].toString(),innings,isSuperOver:false);
      if(events.isEmpty)continue;
      initialInnings=innings;lastEvent=events.last;
      initialTeamABatting=lastEvent['batting_team_id']?.toString()==teamAId;
    }
    if(match['status']=='live' && lastEvent!=null && initialInnings<maxRegularInnings){
      final regularEvents=await _matchService.getBallEvents(match['id'].toString(),initialInnings,isSuperOver:false);
      final legalBalls=regularEvents.where((e)=>e['counts_as_legal_ball']==true).length;
      final wickets=regularEvents.where((e)=>e['is_wicket']==true).length;
      if(legalBalls>=oversLimit*6 || wickets>=(match['wickets_limit'] as int? ?? 10)){
        initialInnings++;
        initialTeamABatting=!initialTeamABatting;
        lastEvent=null;
      }
    }
    if(!widget.readOnly && match['status']=='live'){
      for(var roundStart=5;;roundStart+=2){
        final first=await _matchService.getBallEvents(match['id'].toString(),roundStart,isSuperOver:true);
        if(first.isEmpty)break;
        final second=await _matchService.getBallEvents(match['id'].toString(),roundStart+1,isSuperOver:true);
        final firstTeam=first.first['batting_team_id']?.toString();
        final firstRuns=first.fold<int>(0,(sum,e)=>sum+(e['batter_runs'] as int? ?? 0)+(e['extra_runs'] as int? ?? 0)-(e['penalty_runs'] as int? ?? 0));
        final firstBalls=first.where((e)=>e['counts_as_legal_ball']==true).length;
        final firstWickets=first.where((e)=>e['is_wicket']==true).length;
        if(second.isEmpty){
          initialIsSuperOver=true;
          if(firstBalls>=6 || firstWickets>=2){
            initialInnings=roundStart+1;
            initialTeamABatting=firstTeam!=teamAId;
            lastEvent=null;
          }else{
            initialInnings=roundStart;
            initialTeamABatting=firstTeam==teamAId;
            lastEvent=first.last;
          }
          break;
        }
        final secondTeam=second.first['batting_team_id']?.toString();
        final secondRuns=second.fold<int>(0,(sum,e)=>sum+(e['batter_runs'] as int? ?? 0)+(e['extra_runs'] as int? ?? 0)-(e['penalty_runs'] as int? ?? 0));
        final secondBalls=second.where((e)=>e['counts_as_legal_ball']==true).length;
        final secondWickets=second.where((e)=>e['is_wicket']==true).length;
        initialIsSuperOver=true;
        if(secondBalls<6 && secondWickets<2){
          initialInnings=roundStart+1;initialTeamABatting=secondTeam==teamAId;lastEvent=second.last;break;
        }
        if(firstRuns!=secondRuns){
          initialInnings=roundStart+1;initialTeamABatting=secondTeam==teamAId;lastEvent=second.last;break;
        }
        final nextRound=roundStart+2;
        final roundNumber=((nextRound-5)~/2)+1;
        final firstNextRoundTeamA=roundNumber.isEven;
        initialInnings=nextRound;initialTeamABatting=firstNextRoundTeamA;lastEvent=null;break;
      }
    }
    final persistedInnings=match['current_innings'] as int?;
    if(persistedInnings!=null){
      initialInnings=persistedInnings;
      initialIsSuperOver=match['current_is_super_over']==true;
      final currentEvents=await _matchService.getBallEvents(match['id'].toString(),initialInnings,isSuperOver:initialIsSuperOver);
      lastEvent=currentEvents.isEmpty?null:currentEvents.last;
      if(currentEvents.isNotEmpty){
        initialTeamABatting=currentEvents.first['batting_team_id'].toString()==teamAId;
      }else if(initialIsSuperOver){
        final firstSuperId=match['super_over_first_batting_team_id']?.toString()??teamBId;
        final round=((initialInnings-5)~/2)+1;
        final firstTeamThisRound=round.isOdd?firstSuperId:(firstSuperId==teamAId?teamBId:teamAId);
        initialTeamABatting=initialInnings.isOdd?firstTeamThisRound==teamAId:firstTeamThisRound!=teamAId;
      }else{
        final firstId=match['batting_first_team_id']?.toString()??(initialTeamABatting?teamAId:teamBId);
        initialTeamABatting=initialInnings.isOdd?firstId==teamAId:firstId!=teamAId;
      }
    }
    await Navigator.push(context, MaterialPageRoute(builder: (_) => LiveScoringScreen(
      matchId: match['id'].toString(),
      teamAId: teamAId,
      teamBId: teamBId,
      teamAName: _teamNames[teamAId] ?? 'Team A',
      teamBName: _teamNames[teamBId] ?? 'Team B',
      oversLimit: oversLimit,
      inningsPerTeam: inningsPerTeam,
      matchFormat: (match['match_format']??'Other').toString(),
      wicketsLimit: match['wickets_limit'] as int? ?? 10,
      superBallEnabled: match['super_ball_enabled'] == true,
      outPenaltyEnabled: match['out_penalty_enabled'] == true,
      initialTeamABatting: initialTeamABatting,
      initialInnings: initialInnings,
      initialIsSuperOver: initialIsSuperOver,
      superOverFirstBattingTeamId: match['super_over_first_batting_team_id']?.toString(),
      initialInningsCompleted: match['current_innings_completed'] == true,
    )));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Live Matches'),
        backgroundColor: const Color(0xFF087F5B), foregroundColor: Colors.white,
        actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: _load)]),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text('Unable to load live matches.\n$_error', textAlign: TextAlign.center))
              : _tournaments.isEmpty
                  ? const Center(child: Text('Create a tournament first.'))
                  : Column(children: [
                      Padding(padding: const EdgeInsets.all(16), child: DropdownButtonFormField<String>(
                        value: _selectedTournament,
                        decoration: const InputDecoration(labelText: 'Tournament', border: OutlineInputBorder()),
                        items: _tournaments.map((t) => DropdownMenuItem<String>(
                          value: t['tournamentId'].toString(), child: Text(t['tournamentName'].toString()))).toList(),
                        onChanged: (value) { if (value != null) { _selectedTournament = value; _load(); } },
                      )),
                      Expanded(child: _matches.isEmpty
                          ? const Center(child: Text('No scheduled or live matches at the moment.'))
                          : ListView.builder(
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              itemCount: _matches.length,
                              itemBuilder: (context, index) {
                                final match = _matches[index];
                                final a = match['team_a_id'].toString();
                                final b = match['team_b_id'].toString();
                                return Card(child: ListTile(
                                  leading: Icon(Icons.circle, color: match['status'] == 'live' ? Colors.red : Colors.blueGrey, size: 14),
                                  title: Text("${_teamNames[a] ?? 'Team A'} vs ${_teamNames[b] ?? 'Team B'}",
                                    style: const TextStyle(fontWeight: FontWeight.bold)),
                                  subtitle: Text('${match['status'] == 'live' ? 'LIVE' : 'SCHEDULED'} • ${match['match_format']} • ${match['overs_per_innings']} overs'),
                                  trailing: widget.readOnly
                                    ? const Icon(Icons.arrow_forward_ios,size:16)
                                    : Row(mainAxisSize:MainAxisSize.min,children:[
                                        if(match['status']=='scheduled')...[
                                          IconButton(tooltip:'Cancel Match',icon:const Icon(Icons.event_busy,color:Colors.red),onPressed:()=>_cancelScheduledMatch(match)),
                                          IconButton(tooltip:'Record Walkover',icon:const Icon(Icons.emoji_events,color:Color(0xFF087F5B)),onPressed:()=>_setWalkover(match)),
                                        ],
                                        const Icon(Icons.arrow_forward_ios,size:16),
                                      ]),
                                  onTap: () => _openMatch(match),
                                ));
                              },
                            )),
                    ]),
    );
  }
}
