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
  bool _isSuperOver = false;
  bool _busy = false;

  int get _effectiveOversLimit => _isSuperOver ? 1 : widget.oversLimit;
  int get _maxWickets => _isSuperOver ? 2 : 10;

  String get _battingId => _teamABatting ? widget.teamAId : widget.teamBId;
  String get _bowlingId => _teamABatting ? widget.teamBId : widget.teamAId;
  String get _battingName => _teamABatting ? widget.teamAName : widget.teamBName;

  int get _total => _events.fold<int>(0, (sum, e) =>
      sum + (e['batter_runs'] as int? ?? 0) + (e['extra_runs'] as int? ?? 0) -
      (e['penalty_runs'] as int? ?? 0));

  int get _wickets => _events.where((e) => e['is_wicket'] == true).length;

  int get _legalBalls => _events.where((e) =>
      !['wide', 'no_ball'].contains(e['extra_type'])).length;

  String get _oversText => '${_legalBalls ~/ 6}.${_legalBalls % 6}';
  Map<String, Map<String, int>> get _batterStats {
    final stats = <String, Map<String, int>>{};
    for (final event in _events) {
      final name = (event['striker_name'] ?? 'Unknown batter').toString();
      final row = stats.putIfAbsent(name, () => {'runs': 0, 'balls': 0});
      row['runs'] = row['runs']! + (event['batter_runs'] as int? ?? 0);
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
      if (!['bye', 'leg_bye'].contains(type)) {
        conceded += event['extra_runs'] as int? ?? 0;
      }
      row['runs'] = row['runs']! + conceded;
      if (!['wide', 'no_ball'].contains(type)) row['balls'] = row['balls']! + 1;
      if (event['is_wicket'] == true) row['wickets'] = row['wickets']! + 1;
    }
    return stats;
  }


  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      final data = await _service.getBallEvents(widget.matchId, _innings, isSuperOver: _isSuperOver);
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
    bool wicket = false, int penalty = 0, String? wicketType, bool? superBallDelivery}) async {
    if (_busy) return;
    if (_striker.text.trim().isEmpty || _nonStriker.text.trim().isEmpty ||
        _bowler.text.trim().isEmpty) {
      _show('Please enter batter and bowler names.');
      return;
    }
    if (_wickets >= _maxWickets) {
      _show('All out: $_maxWickets wickets reached. Change innings to continue.');
      return;
    }
    if (_legalBalls >= _effectiveOversLimit * 6) {
      _show('Overs limit reached for this innings.');
      return;
    }
    setState(() => _busy = true);
    try {
      final deliveryIsSuperBall = superBallDelivery ?? (_superBall && widget.superBallEnabled);
      final actualRuns = deliveryIsSuperBall ? runs * 2 : runs;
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
        isSuperBall: deliveryIsSuperBall,
        isSuperOver: _isSuperOver,
        penaltyRuns: penalty,
      );
      final data = await _service.getBallEvents(widget.matchId, _innings, isSuperOver: _isSuperOver);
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
      final data = await _service.getBallEvents(widget.matchId, _innings, isSuperOver: _isSuperOver);
      if (mounted) setState(() => _events = data);
      _show('Last ball undone.');
    } catch (e) {
      _show('Could not undo ball: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<int?> _selectPenaltyRuns({required String title, required String prompt}) async {
    return showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(prompt),
        actions: [
          for (int n = 1; n <= 6; n++)
            TextButton(
              onPressed: () => Navigator.pop(context, n),
              child: Text('-$n'),
            ),
        ],
      ),
    );
  }

  Future<void> _wicket() async {
    // A wicket on a Super Ball uses its own mandatory 1–6 penalty selection.
    if (_superBall && widget.superBallEnabled) {
      final deduction = await _selectPenaltyRuns(
        title: 'Super Ball: Wicket',
        prompt: 'How many runs should be deducted from the team score?',
      );
      if (deduction == null || !mounted) return;
      await _record(
        wicket: true,
        penalty: deduction,
        wicketType: 'out',
        superBallDelivery: true,
      );
      return;
    }

    await _record(wicket: true, wicketType: 'out', superBallDelivery: false);
  }

  Future<void> _outWithPenalty() async {
    if (!widget.outPenaltyEnabled || _busy) return;
    final deduction = await _selectPenaltyRuns(
      title: 'Out with Penalty',
      prompt: 'Select 1–6 runs to deduct from the team total.',
    );
    if (deduction == null || !mounted) return;
    await _record(
      wicket: true,
      penalty: deduction,
      wicketType: 'out',
      superBallDelivery: false,
    );
  }

  Future<void> _extra(String type) async {
    final amount = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(type == 'wide' ? 'Wide runs' : 'No-ball runs'),
        content: const Text('Choose total extra runs to record.'),
        actions: [for (int n = 1; n <= 5; n++)
          TextButton(onPressed: () => Navigator.pop(context, n), child: Text('$n'))],
      ),
    );
    if (amount == null) return;
    await _record(extra: type, extras: amount);
  }

  Future<void> _startSuperOver() async {
    if (_busy || _isSuperOver) return;
    final regularInnings = widget.inningsPerTeam * 2;
    var teamARuns = 0;
    var teamBRuns = 0;
    final battedTeams = <String>{};
    for (var n = 1; n <= regularInnings; n++) {
      final events = await _service.getBallEvents(widget.matchId, n);
      for (final event in events) {
        final teamId = event['batting_team_id']?.toString();
        if (teamId != null) battedTeams.add(teamId);
        final runs = (event['batter_runs'] as int? ?? 0) +
            (event['extra_runs'] as int? ?? 0) -
            (event['penalty_runs'] as int? ?? 0);
        if (teamId == widget.teamAId) teamARuns += runs;
        if (teamId == widget.teamBId) teamBRuns += runs;
      }
    }
    if (!battedTeams.contains(widget.teamAId) || !battedTeams.contains(widget.teamBId)) {
      _show('Both teams must complete their regular innings before a Super Over.');
      return;
    }
    if (teamARuns != teamBRuns) {
      _show('Super Over is available only when the regular match is tied.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Start Super Over?'),
        content: const Text('Regular match is tied. Team A will bat first for one over. Super Over stats and NRR are kept separate.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Start')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _isSuperOver = true;
      _innings = 5;
      _teamABatting = true;
      _events = [];
      _superBall = false;
    });
    await _load();
  }

  Future<void> _finishMatch() async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Finish match?'),
        content: Text(_isSuperOver
            ? 'This will finish the match using the Super Over result.'
            : 'This will finish the regular match. If scores are tied, a Super Over must be played first.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Continue scoring')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Finish match')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final regularInnings = widget.inningsPerTeam * 2;
      var teamARuns = 0;
      var teamBRuns = 0;
      final battingTeams = <String>{};
      for (var n = 1; n <= regularInnings; n++) {
        final events = await _service.getBallEvents(widget.matchId, n, isSuperOver: false);
        for (final event in events) {
          final teamId = event['batting_team_id']?.toString();
          if (teamId != null && teamId.isNotEmpty) battingTeams.add(teamId);
          final runs = (event['batter_runs'] as int? ?? 0) +
              (event['extra_runs'] as int? ?? 0) -
              (event['penalty_runs'] as int? ?? 0);
          if (teamId == widget.teamAId) teamARuns += runs;
          if (teamId == widget.teamBId) teamBRuns += runs;
        }
      }
      if (!battingTeams.contains(widget.teamAId) || !battingTeams.contains(widget.teamBId)) {
        _show('Cannot finish match yet: both teams must have at least one recorded batting innings.');
        return;
      }
      if (!_isSuperOver && teamARuns == teamBRuns) {
        _show('Regular match is tied. Start the Super Over before finishing the match.');
        return;
      }
      if (_isSuperOver) {
        final first = await _service.getBallEvents(widget.matchId, 5, isSuperOver: true);
        final second = await _service.getBallEvents(widget.matchId, 6, isSuperOver: true);
        if (first.isEmpty || second.isEmpty) {
          _show('Both teams must bat in the Super Over before finishing.');
          return;
        }
        int score(List<Map<String, dynamic>> events) => events.fold<int>(
            0, (sum, e) => sum + (e['batter_runs'] as int? ?? 0) +
                (e['extra_runs'] as int? ?? 0) - (e['penalty_runs'] as int? ?? 0));
        if (score(first) == score(second)) {
          _show('Super Over is tied. Another tie-break Super Over is required; match cannot be finalized yet.');
          return;
        }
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
    if (_busy) return;
    final maxInnings = _isSuperOver ? 6 : widget.inningsPerTeam * 2;
    if (_innings >= maxInnings) {
      _show(_isSuperOver ? 'Both Super Over innings are complete.' : 'Maximum $maxInnings innings reached for this match.');
      return;
    }
    final inningsClosedByOvers = _legalBalls >= _effectiveOversLimit * 6;
    final inningsClosedByWickets = _wickets >= _maxWickets;
    if (!inningsClosedByOvers && !inningsClosedByWickets) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('End this innings early?'),
          content: Text('This innings has $_oversText overs and $_wickets wickets. The $_effectiveOversLimit-over limit has not been reached. Continue only if the innings is being ended early.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep scoring')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('End innings')),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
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
    // Super Ball rules may be enabled for the match, but apply only when the scorer toggles this ball on.
    _superBall = false;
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
            Text('${_isSuperOver ? 'SUPER OVER' : 'Innings $_innings'} • $_battingName', style: const TextStyle(color: Colors.white, fontSize: 18)),
            const SizedBox(height: 8),
            Text('$_total / $_wickets', style: const TextStyle(color: Colors.white, fontSize: 36, fontWeight: FontWeight.bold)),
            Text('Overs $_oversText / $_effectiveOversLimit', style: const TextStyle(color: Colors.white, fontSize: 17)),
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
            OutlinedButton(onPressed: _busy ? null : () => _record(extra: 'leg_bye', extras: 1), child: const Text('Leg Bye +1')),
            ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
              onPressed: _busy ? null : _wicket, child: const Text('WICKET')),
            if (widget.outPenaltyEnabled)
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.deepOrange, foregroundColor: Colors.white),
                onPressed: _busy ? null : _outWithPenalty,
                child: const Text('Out with Penalty'),
              ),
          ]),
        ]))),
        Card(child: ListTile(
          title: Text('${_isSuperOver ? 'Super Over' : 'Innings $_innings'} ball events'),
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
                  trailing: Text('R ${entry.value['runs']}  •  B ${entry.value['balls']}')),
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
        if (!_isSuperOver && _innings == widget.inningsPerTeam * 2)
          SizedBox(height: 50, child: ElevatedButton.icon(
            onPressed: _busy ? null : _startSuperOver,
            icon: const Icon(Icons.bolt), label: const Text('Start Super Over (if match tied)'),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.deepOrange, foregroundColor: Colors.white))),
        SizedBox(height: 50, child: ElevatedButton.icon(
          onPressed: _busy ? null : _changeInnings,
          icon: const Icon(Icons.swap_horiz), label: Text(_isSuperOver ? 'Change Super Over Innings' : 'Change Innings / Batting Team'),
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
