import 'package:flutter/material.dart';
import '../services/supabase_match_service.dart';

class PublicMatchDetailsScreen extends StatefulWidget {
  final String matchId;
  final String teamAId;
  final String teamBId;
  final String teamAName;
  final String teamBName;
  final String matchFormat;
  final String matchStatus;
  final int oversLimit;
  final int inningsPerTeam;

  const PublicMatchDetailsScreen({
    super.key,
    required this.matchId,
    required this.teamAId,
    required this.teamBId,
    required this.teamAName,
    required this.teamBName,
    required this.matchFormat,
    required this.matchStatus,
    required this.oversLimit,
    required this.inningsPerTeam,
  });

  @override
  State<PublicMatchDetailsScreen> createState() => _PublicMatchDetailsScreenState();
}

class _PublicMatchDetailsScreenState extends State<PublicMatchDetailsScreen> {
  final _service = SupabaseMatchService();
  bool _loading = true;
  String? _error;
  List<_InningsScorecard> _innings = [];
  List<_MvpScore> _mvpScores = [];
  List<Map<String,dynamic>> _superOverRounds = [];
  String _manualMotmName = '';
  int? _targetRuns;
  bool _targetWasCorrected = false;
  String _walkoverWinnerName = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final matchInfo = await _service.getMatch(widget.matchId);
      final walkoverWinnerId=matchInfo['walkover_winner_team_id']?.toString();
      final walkoverWinnerName=matchInfo['result_type']=='walkover'?(walkoverWinnerId==widget.teamAId?widget.teamAName:widget.teamBName):'';
      final correctedTarget=await _service.getTargetCorrection(widget.matchId,2);
      final result = <_InningsScorecard>[];
      final allEvents = <Map<String, dynamic>>[];
      for (var number = 1; number <= widget.inningsPerTeam * 2; number++) {
        final events = await _service.getBallEvents(widget.matchId, number);
        if (events.isEmpty) continue;
        allEvents.addAll(events);
        final battingId = events.first['batting_team_id'].toString();
        final battingName = battingId == widget.teamAId
            ? widget.teamAName
            : battingId == widget.teamBId
                ? widget.teamBName
                : 'Unknown team';
        result.add(_InningsScorecard.fromEvents(
          number: number,
          teamName: battingName,
          events: events,
        ));
      }
      final superOverRounds=<Map<String,dynamic>>[];
      for(var roundStart=5;;roundStart+=2){
        final first=await _service.getBallEvents(widget.matchId,roundStart,isSuperOver:true);
        if(first.isEmpty)break;
        final second=await _service.getBallEvents(widget.matchId,roundStart+1,isSuperOver:true);
        int score(List<Map<String,dynamic>> events)=>events.fold<int>(0,(sum,e)=>sum+(e['batter_runs'] as int? ?? 0)+(e['extra_runs'] as int? ?? 0)-(e['penalty_runs'] as int? ?? 0));
        int wickets(List<Map<String,dynamic>> events)=>events.where((e)=>e['is_wicket']==true).length;
        int balls(List<Map<String,dynamic>> events)=>events.where((e)=>e['counts_as_legal_ball']==true).length;
        final firstTeamId=first.first['batting_team_id'].toString();
        final secondTeamId=firstTeamId==widget.teamAId?widget.teamBId:widget.teamAId;
        final firstRuns=score(first),secondRuns=score(second);
        var label='Second innings pending';
        if(second.isNotEmpty){
          if(firstRuns==secondRuns)label='Round tied • next Super Over may follow';
          else if(firstRuns>secondRuns)label='${firstTeamId==widget.teamAId?widget.teamAName:widget.teamBName} won this round by ${firstRuns-secondRuns} runs';
          else label='${secondTeamId==widget.teamAId?widget.teamAName:widget.teamBName} won this round by ${2-wickets(second)} wickets';
        }
        superOverRounds.add({
          'round':'Super Over Round ${((roundStart-5)~/2)+1}',
          'firstTeamName':firstTeamId==widget.teamAId?widget.teamAName:widget.teamBName,
          'firstScore':'$firstRuns/${wickets(first)} • ${balls(first)~/6}.${balls(first)%6} overs',
          'secondTeamName':secondTeamId==widget.teamAId?widget.teamAName:widget.teamBName,
          'secondScore':second.isEmpty?'Not started':'$secondRuns/${wickets(second)} • ${balls(second)~/6}.${balls(second)%6} overs',
          'result':label,
        });
        if(second.isEmpty || firstRuns!=secondRuns)break;
      }
      if (mounted) setState(() {
        _innings = result;
        _superOverRounds = superOverRounds;
        _mvpScores = _calculateMvp(allEvents);
        _manualMotmName = (matchInfo['motm_player_name'] ?? '').toString().trim();
        _walkoverWinnerName=walkoverWinnerName;
        final firstInnings=result.where((i)=>i.number==1).toList();
        _targetRuns=correctedTarget??(firstInnings.isNotEmpty?firstInnings.first.runs+1:null);
        _targetWasCorrected=correctedTarget!=null;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  List<_MvpScore> _calculateMvp(List<Map<String, dynamic>> events) {
    final scores = <String, _MvpScore>{};
    _MvpScore getPlayer(String? id, String name) {
      final key = id == null || id.isEmpty ? 'name:$name' : 'id:$id';
      return scores.putIfAbsent(key, () => _MvpScore(name));
    }
    for (final event in events) {
      final batterName = (event['striker_name'] ?? 'Unknown batter').toString();
      final batter = getPlayer(event['striker_player_id']?.toString(), batterName);
      final runs = event['batter_runs'] as int? ?? 0;
      final extraType = (event['extra_type'] ?? 'none').toString();
      batter.battingRuns += runs;
      if (extraType != 'wide' && event['wicket_type'] != 'retired') batter.ballsFaced++;
      final bowlerName = (event['bowler_name'] ?? 'Unknown bowler').toString();
      final bowler = getPlayer(event['bowler_player_id']?.toString(), bowlerName);
      const creditedWickets = {'bowled','caught','lbw','stumped','hit_wicket'};
      if (event['is_wicket']==true && creditedWickets.contains(event['wicket_type'])) bowler.wickets++;
      if (event['is_wicket']==true && {'caught','one_hand_one_bounce'}.contains(event['wicket_type'])) {
        final fielderName=(event['fielder_name'] ?? '').toString();
        if (fielderName.isNotEmpty) getPlayer(event['fielder_player_id']?.toString(),fielderName).fieldingPoints++;
      }
      if (event['is_wicket']==true && event['wicket_type']=='stumped') {
        final keeperName=(event['wicketkeeper_name'] ?? '').toString();
        if (keeperName.isNotEmpty) getPlayer(event['wicketkeeper_player_id']?.toString(),keeperName).fieldingPoints++;
      }
      if (event['is_wicket']==true && event['wicket_type']=='run_out') {
        final fielderName=(event['fielder_name'] ?? '').toString();
        if (fielderName.isNotEmpty) getPlayer(event['fielder_player_id']?.toString(),fielderName).fieldingPoints++;
      }
    }
    final result=scores.values.toList()..sort((a,b)=>b.points.compareTo(a.points));
    return result.where((p)=>p.points>0).toList();
  }

  String _overs(int balls) => '${balls ~/ 6}.${balls % 6}';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        title: const Text('Match Scorecard'),
        backgroundColor: const Color(0xFF087F5B),
        foregroundColor: Colors.white,
        actions: [IconButton(
          tooltip: 'Refresh scorecard',
          icon: const Icon(Icons.refresh),
          onPressed: _load,
        )],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text('Unable to load scorecard.\n$_error', textAlign: TextAlign.center),
                ))
              : ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    Card(
                      color: const Color(0xFF087F5B),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(children: [
                          Text(
                            '${widget.teamAName}  vs  ${widget.teamBName}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${widget.matchStatus.toUpperCase()} • ${widget.matchFormat} • ${widget.oversLimit} overs',
                            style: const TextStyle(color: Colors.white70),
                          ),
                        ]),
                      ),
                    ),
                    if(_walkoverWinnerName.isNotEmpty)
                      Card(child:Padding(padding:const EdgeInsets.all(14),child:Row(children:[
                        const Icon(Icons.emoji_events,color:Color(0xFF087F5B),size:30),
                        const SizedBox(width:10),
                        Expanded(child:Text('$_walkoverWinnerName won by Walkover (W/O). No player statistics or NRR are recorded.',style:const TextStyle(fontWeight:FontWeight.bold))),
                      ]))),
                    if (_targetRuns!=null && (_innings.any((i)=>i.number==2) || widget.matchStatus=='live'))
                      Card(child:Padding(padding:const EdgeInsets.all(14),child:Row(children:[
                        const Icon(Icons.flag,color:Color(0xFF087F5B)),
                        const SizedBox(width:10),
                        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                          Text('Second Innings Target: $_targetRuns',style:const TextStyle(fontWeight:FontWeight.bold,fontSize:16)),
                          if(_targetWasCorrected)const Text('Corrected • Old Scoring Mistake',style:TextStyle(color:Colors.grey,fontSize:12)),
                        ])),
                      ]))),
                    if(_superOverRounds.isNotEmpty)
                      Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                        const Text('Super Over Scorecard',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
                        const SizedBox(height:8),
                        for(final round in _superOverRounds)...[
                          Text(round['round'].toString(),style:const TextStyle(fontWeight:FontWeight.bold,color:Color(0xFF087F5B))),
                          const SizedBox(height:4),
                          Text('${round['firstTeamName']}  ${round['firstScore']}'),
                          Text('${round['secondTeamName']}  ${round['secondScore']}'),
                          Text(round['result'].toString(),style:const TextStyle(fontSize:12,color:Colors.grey)),
                          const Divider(),
                        ],
                      ]))),
                    if (_mvpScores.isNotEmpty)
                      Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Player of the Match • MVP Points', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 6),
                          Text(_manualMotmName.isNotEmpty
                              ? 'Player of the Match: $_manualMotmName'
                              : _mvpScores.length > 1 && _mvpScores[0].points == _mvpScores[1].points
                                  ? 'MVP points are tied at ${_mvpScores[0].points}; scorer selection is needed.'
                                  : 'MOTM MVP leader: ${_mvpScores.first.name} (${_mvpScores.first.points} points)',
                            style: const TextStyle(color: Color(0xFF087F5B), fontWeight: FontWeight.w600)),
                          const SizedBox(height: 8),
                          for (final player in _mvpScores.take(3))
                            ListTile(dense: true, contentPadding: EdgeInsets.zero,
                              title: Text(player.name),
                              trailing: Text('${player.points} pts', style: const TextStyle(fontWeight: FontWeight.bold))),
                          const Text('Provisional points: batting and credited bowling wickets. Wicket-haul bonus stacking still needs the finalized rule.',
                            style: TextStyle(fontSize: 12, color: Colors.grey)),
                        ],
                      ))),
                    if (_innings.isEmpty)
                      Card(child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Text(_walkoverWinnerName.isNotEmpty?'No innings or player statistics are recorded for this walkover.':'No balls have been recorded for this match yet.'),
                      )),
                    for (final inning in _innings) ...[
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(
                              'Innings ${inning.number} — ${inning.teamName}',
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${inning.runs}/${inning.wickets}  •  ${_overs(inning.legalBalls)} overs',
                              style: const TextStyle(fontSize: 22, color: Color(0xFF087F5B), fontWeight: FontWeight.bold),
                            ),
                            Text('Extras: ${inning.extras}'),
                            const Divider(height: 22),
                            const Text('Batting', style: TextStyle(fontWeight: FontWeight.bold)),
                            const SizedBox(height: 6),
                            for (final batter in inning.batters.values)
                              ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(batter.name),
                                subtitle: Text(batter.dismissal ?? 'Not out'),
                                trailing: Text(
                                  'R ${batter.runs}  B ${batter.balls}  4s ${batter.fours}  6s ${batter.sixes}  SR ${batter.strikeRate.toStringAsFixed(1)}',
                                  textAlign: TextAlign.end,
                                ),
                              ),
                            const Divider(height: 22),
                            const Text('Bowling', style: TextStyle(fontWeight: FontWeight.bold)),
                            const SizedBox(height: 6),
                            for (final bowler in inning.bowlers.values)
                              ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(bowler.name),
                                trailing: Text(
                                  'O ${_overs(bowler.legalBalls)}  R ${bowler.runs}  W ${bowler.wickets}  Econ ${bowler.economy.toStringAsFixed(2)}',
                                  textAlign: TextAlign.end,
                                ),
                              ),
                            const Divider(height: 22),
                            const Text('Ball-by-ball', style: TextStyle(fontWeight: FontWeight.bold)),
                            const SizedBox(height: 6),
                            for (final event in inning.events)
                              ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  '${event.overNumber}.${event.ballNumber}  •  ${event.striker}  •  ${event.description}',
                                ),
                                subtitle: Text('Bowler: ${event.bowler}'),
                                trailing: event.isWicket
                                    ? const Icon(Icons.sports_cricket, color: Colors.red)
                                    : Text('+ ${event.teamRuns}'),
                              ),
                          ]),
                        ),
                      ),
                    ],
                  ],
                ),
    );
  }
}

class _MvpScore {
  final String name;
  int battingRuns = 0;
  int ballsFaced = 0;
  int wickets = 0;
  int fieldingPoints = 0;
  _MvpScore(this.name);
  int get points {
    var result = battingRuns >= 10 ? battingRuns ~/ 10 : 0;
    if (battingRuns >= 10 && ballsFaced > 0 && battingRuns * 100 / ballsFaced >= 130) result++;
    if (battingRuns >= 100) result += 3;
    else if (battingRuns >= 50) result++;
    result += wickets * 2;
    result += fieldingPoints;
    return result;
  }
}

class _InningsScorecard {
  final int number;
  final String teamName;
  final int runs;
  final int wickets;
  final int legalBalls;
  final int extras;
  final Map<String, _BatterScore> batters;
  final Map<String, _BowlerScore> bowlers;
  final List<_BallDisplay> events;

  const _InningsScorecard({
    required this.number,
    required this.teamName,
    required this.runs,
    required this.wickets,
    required this.legalBalls,
    required this.extras,
    required this.batters,
    required this.bowlers,
    required this.events,
  });

  factory _InningsScorecard.fromEvents({
    required int number,
    required String teamName,
    required List<Map<String, dynamic>> events,
  }) {
    var runs = 0;
    var wickets = 0;
    var legalBalls = 0;
    var extras = 0;
    final batters = <String, _BatterScore>{};
    final bowlers = <String, _BowlerScore>{};
    final display = <_BallDisplay>[];

    for (final event in events) {
      final striker = (event['striker_name'] ?? 'Unknown batter').toString();
      final bowler = (event['bowler_name'] ?? 'Unknown bowler').toString();
      final batterRuns = event['batter_runs'] as int? ?? 0;
      final extraRuns = event['extra_runs'] as int? ?? 0;
      final penaltyRuns = event['penalty_runs'] as int? ?? 0;
      final extraType = (event['extra_type'] ?? 'none').toString();
      final isWicket = event['is_wicket'] == true;
      final teamRuns = batterRuns + extraRuns - penaltyRuns;
      final legal = event['counts_as_legal_ball'] == true;

      runs += teamRuns;
      if (isWicket) wickets++;
      if (legal) legalBalls++;
      if (extraType != 'none') extras += extraRuns;

      final batter = batters.putIfAbsent(striker, () => _BatterScore(striker));
      batter.runs += batterRuns;
      if (extraType != 'wide' && event['wicket_type'] != 'retired') batter.balls++;
      final note = (event['note'] ?? '').toString();
      if (note == 'boundary_4') batter.fours++;
      if (note == 'boundary_6') batter.sixes++;
      if (isWicket) batter.dismissal = (event['wicket_type'] ?? 'Out').toString().replaceAll('_', ' ');

      final bowlerScore = bowlers.putIfAbsent(bowler, () => _BowlerScore(bowler));
      if (!['bye', 'leg_bye'].contains(extraType)) {
        bowlerScore.runs += batterRuns + extraRuns;
      }
      if (legal) bowlerScore.legalBalls++;
      const credited = {'bowled', 'caught', 'lbw', 'stumped', 'hit_wicket'};
      if (isWicket && credited.contains(event['wicket_type'])) bowlerScore.wickets++;

      final overNumber = event['over_number'] as int? ?? 0;
      final ballNumber = event['ball_number'] as int? ?? 1;
      var description = '$batterRuns run(s)';
      if (extraType != 'none') description += ' • ${extraType.replaceAll('_', ' ')} $extraRuns';
      if (penaltyRuns > 0) description += ' • penalty -$penaltyRuns';
      if (isWicket) description += ' • WICKET (${(event['wicket_type'] ?? 'out').toString().replaceAll('_', ' ')})';
      display.add(_BallDisplay(
        overNumber: overNumber,
        ballNumber: ballNumber,
        striker: striker,
        bowler: bowler,
        description: description,
        teamRuns: teamRuns,
        isWicket: isWicket,
      ));
    }
    return _InningsScorecard(
      number: number,
      teamName: teamName,
      runs: runs,
      wickets: wickets,
      legalBalls: legalBalls,
      extras: extras,
      batters: batters,
      bowlers: bowlers,
      events: display,
    );
  }
}

class _BatterScore {
  final String name;
  int runs = 0;
  int balls = 0;
  int fours = 0;
  int sixes = 0;
  String? dismissal;
  _BatterScore(this.name);
  double get strikeRate => balls == 0 ? 0 : runs * 100 / balls;
}

class _BowlerScore {
  final String name;
  int runs = 0;
  int legalBalls = 0;
  int wickets = 0;
  _BowlerScore(this.name);
  double get economy => legalBalls == 0 ? 0 : runs / (legalBalls / 6);
}

class _BallDisplay {
  final int overNumber;
  final int ballNumber;
  final String striker;
  final String bowler;
  final String description;
  final int teamRuns;
  final bool isWicket;
  const _BallDisplay({
    required this.overNumber,
    required this.ballNumber,
    required this.striker,
    required this.bowler,
    required this.description,
    required this.teamRuns,
    required this.isWicket,
  });
}
