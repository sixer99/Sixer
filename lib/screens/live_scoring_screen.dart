import 'package:flutter/material.dart';
import '../services/supabase_match_service.dart';

class LiveScoringScreen extends StatefulWidget {
  final String matchId;
  final String teamAId;
  final String teamBId;
  final String teamAName;
  final String teamBName;
  final int oversLimit;
  final int inningsPerTeam;
  final bool superBallEnabled;
  final bool outPenaltyEnabled;

  const LiveScoringScreen({
    super.key,
    required this.matchId,
    required this.teamAId,
    required this.teamBId,
    required this.teamAName,
    required this.teamBName,
    required this.oversLimit,
    required this.inningsPerTeam,
    required this.superBallEnabled,
    required this.outPenaltyEnabled,
  });

  @override
  State<LiveScoringScreen> createState() => _LiveScoringScreenState();
}

class _LiveScoringScreenState extends State<LiveScoringScreen> {
  final _service = SupabaseMatchService();
  final _striker = TextEditingController(text: 'Batsman 1');
  final _nonStriker = TextEditingController(text: 'Batsman 2');
  final _bowler = TextEditingController(text: 'Bowler 1');
  List<Map<String, dynamic>> _events = [];
  int _innings = 1;
  bool _teamABatting = true;
  bool _superBall = false;
  bool _busy = false;

  String get _battingId => _teamABatting ? widget.teamAId : widget.teamBId;
  String get _bowlingId => _teamABatting ? widget.teamBId : widget.teamAId;
  String get _battingName => _teamABatting ? widget.teamAName : widget.teamBName;

  int get _total => _events.fold<int>(0, (sum, e) =>
      sum + (e['batter_runs'] as int? ?? 0) + (e['extra_runs'] as int? ?? 0) -
      (e['penalty_runs'] as int? ?? 0));

  int get _wickets => _events.where((e) => e['is_wicket'] == true).length;

  int get _legalBalls => _events.where((e) {
    final type = e['extra_type']?.toString();
    final note = (e['note'] ?? '').toString();
    return !['wide', 'no_ball'].contains(type) && !note.startsWith('nb_');
  }).length;

  String get _oversText => '${_legalBalls ~/ 6}.${_legalBalls % 6}';
  Map<String, Map<String, int>> get _batterStats {
    final stats = <String, Map<String, int>>{};
    for (final event in _events) {
      final name = (event['striker_name'] ?? 'Unknown batter').toString();
      final row = stats.putIfAbsent(name, () => {'runs': 0, 'balls': 0, 'fours': 0, 'sixes': 0});
      final batterRuns = event['batter_runs'] as int? ?? 0;
      row['runs'] = row['runs']! + batterRuns;
      if (batterRuns == 4) row['fours'] = row['fours']! + 1;
      if (batterRuns == 6) row['sixes'] = row['sixes']! + 1;
      final note = (event['note'] ?? '').toString();
      if (event['extra_type'] != 'wide') row['balls'] = row['balls']! + 1;
    }
    return stats;
  }

  Map<String, Map<String, int>> get _bowlerStats {
    final stats = <String, Map<String, int>>{};
    for (final event in _events) {
      final name = (event['bowler_name'] ?? 'Unknown bowler').toString();
      final row = stats.putIfAbsent(name, () => {'runs': 0, 'balls': 0, 'wickets': 0});
      final type = event['extra_type']?.toString() ?? 'none';
      var conceded = event['batter_runs'] as int? ?? 0;
      final recordedExtras = event['extra_runs'] as int? ?? 0;
      final note = (event['note'] ?? '').toString();
      if (note.startsWith('nb_bye:') || note.startsWith('nb_leg_bye:')) {
        conceded += 1;
      } else if (type != 'bye' && type != 'leg_bye') {
        conceded += recordedExtras;
      }
      row['runs'] = row['runs']! + conceded;
      if (!['wide', 'no_ball'].contains(type) && !note.startsWith('nb_')) row['balls'] = row['balls']! + 1;
      if (event['is_wicket'] == true) row['wickets'] = row['wickets']! + 1;
    }
    return stats;
  }


  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      final data = await _service.getBallEvents(widget.matchId, _innings);
      if (mounted) setState(() => _events = data);
    } catch (e) {
      _show('Unable to load score: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _record({int runs = 0, String extra = 'none', int extras = 0,
    bool wicket = false, int penalty = 0, String? wicketType, String? note}) async {
    if (_busy) return;
    if (_striker.text.trim().isEmpty || _nonStriker.text.trim().isEmpty ||
        _bowler.text.trim().isEmpty) {
      _show('Please enter batter and bowler names.');
      return;
    }
    if (_legalBalls >= widget.oversLimit * 6) {
      _show('Overs limit reached for this innings.');
      return;
    }
    setState(() => _busy = true);
    try {
      final actualRuns = _superBall && widget.superBallEnabled ? runs * 2 : runs;
      final nextBall = _legalBalls;
      await _service.addBallEvent(
        matchId: widget.matchId,
        inningsNumber: _innings,
        battingTeamId: _battingId,
        bowlingTeamId: _bowlingId,
        overNumber: nextBall ~/ 6,
        ballNumber: (nextBall % 6) + 1,
        strikerName: _striker.text,
        nonStrikerName: _nonStriker.text,
        bowlerName: _bowler.text,
        batterRuns: actualRuns,
        extraType: extra,
        extraRuns: extras,
        isWicket: wicket,
        wicketType: wicketType,
        isSuperBall: _superBall,
        penaltyRuns: penalty,
        note: note,
      );
      final data = await _service.getBallEvents(widget.matchId, _innings);
      if (mounted) setState(() => _events = data);
    } catch (e) {
      _show('Could not record ball: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _undoLastBall() async {
    if (_busy || _events.isEmpty) return;
    final latest = _events.last;
    final eventId = latest['id']?.toString();
    if (eventId == null || eventId.isEmpty) {
      _show('Cannot undo: ball event ID is missing.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Undo last ball?'),
        content: const Text('The most recently recorded ball will be removed from this innings.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Undo')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _service.deleteBallEvent(eventId);
      final data = await _service.getBallEvents(widget.matchId, _innings);
      if (mounted) setState(() => _events = data);
      _show('Last ball undone.');
    } catch (e) {
      _show('Could not undo ball: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _wicket() async {
    int deduction = 0;
    if (widget.outPenaltyEnabled) {
      final picked = await showDialog<int>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Out penalty runs'),
          content: const Text('Select runs to deduct (0–6).'),
          actions: [for (int n = 0; n <= 6; n++)
            TextButton(onPressed: () => Navigator.pop(context, n), child: Text('$n'))],
        ),
      );
      if (picked == null) return;
      deduction = picked;
    }
    await _record(wicket: true, penalty: deduction, wicketType: 'out');
  }

  Future<int?> _pickRuns(String title, String prompt, int min, int max) {
    return showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(prompt),
        actions: [for (int n = min; n <= max; n++)
          TextButton(onPressed: () => Navigator.pop(context, n), child: Text('$n'))],
      ),
    );
  }

  Future<void> _extra(String type) async {
    if (type == 'wide') {
      final additional = await _pickRuns('Wide', 'Select: Only Wide (0) or Wide + additional runs (1–6).', 0, 6);
      if (additional == null) return;
      await _record(extra: 'wide', extras: 1 + additional, note: 'wide_additional:$additional');
      return;
    }

    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('No Ball'),
        content: const Text('Choose the run type with No Ball.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, 'only'), child: const Text('Only No Ball')),
          TextButton(onPressed: () => Navigator.pop(context, 'bat'), child: const Text('NB + Bat runs')),
          TextButton(onPressed: () => Navigator.pop(context, 'bye'), child: const Text('NB + Bye')),
          TextButton(onPressed: () => Navigator.pop(context, 'leg_bye'), child: const Text('NB + Leg Bye')),
        ],
      ),
    );
    if (choice == null) return;
    if (choice == 'only') {
      await _record(extra: 'no_ball', extras: 1, note: 'nb_only');
      return;
    }
    final runs = await _pickRuns('No Ball + ' + (choice == 'bat' ? 'Bat' : choice == 'bye' ? 'Bye' : 'Leg Bye'),
      'Select additional runs (1–9).', 1, 9);
    if (runs == null) return;
    if (choice == 'bat') {
      await _record(runs: runs, extra: 'no_ball', extras: 1, note: 'nb_bat:$runs');
    } else {
      await _record(extra: choice, extras: 1 + runs,
        note: choice == 'bye' ? 'nb_bye:$runs' : 'nb_leg_bye:$runs');
    }
  }

  Future<void> _legByeMenu() async {
    if (_busy) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Container(
          width: MediaQuery.of(dialogContext).size.width * 0.90,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: const Color(0xFF3D568A),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(children: [
                IconButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  icon: const Icon(Icons.close, color: Colors.black, size: 28),
                ),
                const SizedBox(width: 4),
                const Text('Leg Byes',
                  style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
              ]),
              const SizedBox(height: 24),
              Wrap(
                alignment: WrapAlignment.spaceEvenly,
                spacing: 10,
                runSpacing: 24,
                children: [
                  for (int n = 1; n <= 8; n++)
                    SizedBox(
                      width: 68,
                      height: 68,
                      child: ElevatedButton(
                        onPressed: () {
                          Navigator.pop(dialogContext);
                          _record(extra: 'leg_bye', extras: n, note: 'leg_bye:$n');
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFE6E3DA),
                          foregroundColor: Colors.black,
                          shape: const CircleBorder(),
                          padding: EdgeInsets.zero,
                          elevation: 0,
                        ),
                        child: Text('$n-LB',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 18),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _finishMatch() async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Finish match?'),
        content: const Text('This will mark the match as completed and include it in Match Results and Points Table.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Continue scoring')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Finish match')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      // Only complete a match once both teams have actually batted at least once.
      final battingTeams = <String>{};
      final maxInnings = widget.inningsPerTeam * 2;
      for (var inningsNumber = 1; inningsNumber <= maxInnings; inningsNumber++) {
        final events = await _service.getBallEvents(widget.matchId, inningsNumber);
        for (final event in events) {
          final teamId = event['batting_team_id']?.toString();
          if (teamId != null && teamId.isNotEmpty) battingTeams.add(teamId);
        }
      }
      if (!battingTeams.contains(widget.teamAId) || !battingTeams.contains(widget.teamBId)) {
        _show('Cannot finish match yet: both teams must have at least one recorded batting innings.');
        return;
      }
      await _service.updateMatchStatus(widget.matchId, 'completed');
      _show('Match marked as completed.');
      if (mounted) Navigator.pop(context);
    } catch (e) {
      _show('Could not finish match: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changeInnings() async {
    final maxInnings = widget.inningsPerTeam * 2;
    if (_innings >= maxInnings) {
      _show('Maximum $maxInnings innings reached for this match.');
      return;
    }
    setState(() {
      _innings++;
      _teamABatting = !_teamABatting;
      _events = [];
      _superBall = false;
    });
    await _load();
  }

  @override
  void initState() {
    super.initState();
    _superBall = widget.superBallEnabled;
    _load();
  }

  @override
  void dispose() {
    _striker.dispose();
    _nonStriker.dispose();
    _bowler.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(title: const Text('Live Scoring'),
        backgroundColor: const Color(0xFF087F5B), foregroundColor: Colors.white),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(color: const Color(0xFF087F5B), child: Padding(
          padding: const EdgeInsets.all(18), child: Column(children: [
            Text('Innings $_innings • $_battingName', style: const TextStyle(color: Colors.white, fontSize: 18)),
            const SizedBox(height: 8),
            Text('$_total / $_wickets', style: const TextStyle(color: Colors.white, fontSize: 36, fontWeight: FontWeight.bold)),
            Text('Overs $_oversText / ${widget.oversLimit}', style: const TextStyle(color: Colors.white, fontSize: 17)),
          ]),
        )),
        Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
          TextField(controller: _striker, decoration: const InputDecoration(labelText: 'Striker')),
          TextField(controller: _nonStriker, decoration: const InputDecoration(labelText: 'Non-striker')),
          TextField(controller: _bowler, decoration: const InputDecoration(labelText: 'Bowler')),
        ]))),
        if (widget.superBallEnabled)
          SwitchListTile(title: const Text('Super Ball'), subtitle: const Text('Runs scored on this ball will be doubled'),
            value: _superBall, onChanged: (v) => setState(() => _superBall = v)),
        Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
          const Text('RUNS', style: TextStyle(fontWeight: FontWeight.bold)),
          Wrap(spacing: 8, runSpacing: 8, children: [for (int n = 0; n <= 6; n++)
            SizedBox(width: 64, height: 54, child: ElevatedButton(
              onPressed: _busy ? null : () => _record(runs: n),
              child: Text('$n', style: const TextStyle(fontSize: 20))))]),
          const SizedBox(height: 12),
          Wrap(spacing: 8, children: [
            OutlinedButton(onPressed: _busy ? null : () => _extra('wide'), child: const Text('Wide')),
            OutlinedButton(onPressed: _busy ? null : () => _extra('no_ball'), child: const Text('No Ball')),
            OutlinedButton(onPressed: _busy ? null : () => _record(extra: 'bye', extras: 1), child: const Text('Bye +1')),
            OutlinedButton(onPressed: _busy ? null : _legByeMenu, child: const Text('Leg Bye')),
            ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
              onPressed: _busy ? null : _wicket, child: const Text('WICKET')),
          ]),
        ]))),
        Card(child: ListTile(
          title: Text('Innings $_innings ball events'),
          subtitle: Text('${_events.length} events recorded'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(
              tooltip: 'Undo last ball',
              icon: const Icon(Icons.undo, color: Colors.deepOrange),
              onPressed: _busy || _events.isEmpty ? null : _undoLastBall,
            ),
            IconButton(icon: const Icon(Icons.refresh), onPressed: _busy ? null : _load),
          ]),
        )),
        if (_batterStats.isNotEmpty)
          Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('BATTER STATS', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              for (final entry in _batterStats.entries)
                ListTile(dense: true, title: Text(entry.key),
                  trailing: Text('R ${entry.value['runs']}  •  B ${entry.value['balls']}  •  4s ${entry.value['fours']}  •  6s ${entry.value['sixes']}')),
            ],
          ))),
        if (_bowlerStats.isNotEmpty)
          Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('BOWLER STATS', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              for (final entry in _bowlerStats.entries)
                ListTile(dense: true, title: Text(entry.key),
                  trailing: Text('O ${entry.value['balls']! ~/ 6}.${entry.value['balls']! % 6}  •  R ${entry.value['runs']}  •  W ${entry.value['wickets']}')),
            ],
          ))),
        SizedBox(height: 50, child: ElevatedButton.icon(
          onPressed: _busy ? null : _changeInnings,
          icon: const Icon(Icons.swap_horiz), label: const Text('Change Innings / Batting Team'),
          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF087F5B), foregroundColor: Colors.white))),
        const SizedBox(height: 10),
        SizedBox(height: 50, child: ElevatedButton.icon(
          onPressed: _busy ? null : _finishMatch,
          icon: const Icon(Icons.flag), label: const Text('Finish Match'),
          style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white))),
      ]),
    );
  }
}
