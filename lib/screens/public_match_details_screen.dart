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
      final result = <_InningsScorecard>[];
      for (var number = 1; number <= widget.inningsPerTeam * 2; number++) {
        final events = await _service.getBallEvents(widget.matchId, number);
        if (events.isEmpty) continue;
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
      if (mounted) setState(() {
        _innings = result;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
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
                    if (_innings.isEmpty)
                      const Card(child: Padding(
                        padding: EdgeInsets.all(18),
                        child: Text('No balls have been recorded for this match yet.'),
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
      final legal = !['wide', 'no_ball'].contains(extraType);

      runs += teamRuns;
      if (isWicket) wickets++;
      if (legal) legalBalls++;
      if (extraType != 'none') extras += extraRuns;

      final batter = batters.putIfAbsent(striker, () => _BatterScore(striker));
      batter.runs += batterRuns;
      if (extraType != 'wide') batter.balls++;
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
