import 'package:flutter/material.dart';
import '../services/supabase_match_service.dart';
import '../services/supabase_player_service.dart';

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
  final bool initialTeamABatting;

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
    this.initialTeamABatting = true,
  });

  @override
  State<LiveScoringScreen> createState() => _LiveScoringScreenState();
}

class _LiveScoringScreenState extends State<LiveScoringScreen> {
  final _service = SupabaseMatchService();
  final _playerService = SupabasePlayerService();
  final _striker = TextEditingController();
  final _nonStriker = TextEditingController();
  final _bowler = TextEditingController();
  List<Map<String, dynamic>> _teamASquad = [];
  List<Map<String, dynamic>> _teamBSquad = [];
  String? _strikerPlayerId;
  String? _nonStrikerPlayerId;
  String? _bowlerPlayerId;
  bool _lineupReady = false;
  bool _replacementPending = false;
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
      final row = stats.putIfAbsent(name, () => {'runs': 0, 'balls': 0, 'fours': 0, 'sixes': 0});
      final note = (event['note'] ?? '').toString();
      if (note == 'boundary_4') row['fours'] = row['fours']! + 1;
      if (note == 'boundary_6') row['sixes'] = row['sixes']! + 1;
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
      // Bowler is credited only for bowled, caught, LBW, stumped, and hit-wicket dismissals.
      const creditedWicketTypes = {'bowled', 'caught', 'lbw', 'stumped', 'hit_wicket'};
      if (event['is_wicket'] == true && creditedWicketTypes.contains(event['wicket_type'])) {
        row['wickets'] = row['wickets']! + 1;
      }
    }
    return stats;
  }


  Future<void> _prepareLineup() async {
    try {
      final squads = await Future.wait([
        _playerService.getTeamSquad(widget.teamAId),
        _playerService.getTeamSquad(widget.teamBId),
      ]);
      if (!mounted) return;
      setState(() { _teamASquad = squads[0]; _teamBSquad = squads[1]; });
      await _load();
      if (!mounted) return;
      if (_events.isEmpty) {
        await _chooseOpeningLineup();
      } else {
        final last = _events.last;
        _striker.text = (last['striker_name'] ?? '').toString();
        _nonStriker.text = (last['non_striker_name'] ?? '').toString();
        _bowler.text = (last['bowler_name'] ?? '').toString();
        _strikerPlayerId = last['striker_player_id']?.toString();
        _nonStrikerPlayerId = last['non_striker_player_id']?.toString();
        _bowlerPlayerId = last['bowler_player_id']?.toString();
        _lineupReady = true;
        if (last['is_wicket'] == true && _wickets < _maxWickets) {
          _replacementPending = true;
          await _selectReplacementForDismissal(last);
        }
      }
    } catch (e) {
      _show('Unable to load team squads: $e');
    }
  }

  Future<void> _chooseOpeningLineup() async {
    final battingSquad = _teamABatting ? _teamASquad : _teamBSquad;
    final bowlingSquad = _teamABatting ? _teamBSquad : _teamASquad;
    if (battingSquad.length < 2 || bowlingSquad.isEmpty) {
      _show('Squad selection is required. Add at least 2 players to the batting team and 1 player to the bowling team in Manage Teams > Squad, then open scoring again.');
      if (mounted) Navigator.pop(context);
      return;
    }
    String? strikerId = battingSquad[0]['id'].toString();
    String? nonStrikerId = battingSquad[1]['id'].toString();
    String? bowlerId = bowlingSquad[0]['id'].toString();
    final selected = await showDialog<bool>(context: context, barrierDismissible: false, builder: (ctx) => StatefulBuilder(builder: (ctx, setDialogState) => AlertDialog(
      title: const Text('Select Opening Players'),
      content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Batting: ${_battingName}', style: const TextStyle(fontWeight: FontWeight.bold)),
        DropdownButtonFormField<String>(value: strikerId, decoration: const InputDecoration(labelText: 'Opening Batsman 1 *'), items: battingSquad.map((p)=>DropdownMenuItem(value:p['id'].toString(),child:Text(p['player_name'].toString()))).toList(), onChanged:(v)=>setDialogState(() { strikerId=v; if (nonStrikerId==v) nonStrikerId=battingSquad.firstWhere((p)=>p['id'].toString()!=v)['id'].toString(); })),
        DropdownButtonFormField<String>(value: nonStrikerId, decoration: const InputDecoration(labelText: 'Opening Batsman 2 *'), items: battingSquad.where((p)=>p['id'].toString()!=strikerId).map((p)=>DropdownMenuItem(value:p['id'].toString(),child:Text(p['player_name'].toString()))).toList(), onChanged:(v)=>setDialogState(()=>nonStrikerId=v)),
        Text('Bowling: ${_teamABatting ? widget.teamBName : widget.teamAName}', style: const TextStyle(fontWeight: FontWeight.bold)),
        DropdownButtonFormField<String>(value: bowlerId, decoration: const InputDecoration(labelText: 'Opening Bowler *'), items: bowlingSquad.map((p)=>DropdownMenuItem(value:p['id'].toString(),child:Text(p['player_name'].toString()))).toList(), onChanged:(v)=>setDialogState(()=>bowlerId=v)),
      ])),
      actions: [FilledButton(onPressed: strikerId != null && nonStrikerId != null && bowlerId != null && strikerId != nonStrikerId ? ()=>Navigator.pop(ctx,true) : null, child: const Text('Start Scoring'))],
    )));
    if (selected != true || !mounted) return;
    final striker = battingSquad.firstWhere((p)=>p['id'].toString()==strikerId);
    final nonStriker = battingSquad.firstWhere((p)=>p['id'].toString()==nonStrikerId);
    final bowler = bowlingSquad.firstWhere((p)=>p['id'].toString()==bowlerId);
    setState(() {
      _striker.text = striker['player_name'].toString(); _strikerPlayerId = strikerId;
      _nonStriker.text = nonStriker['player_name'].toString(); _nonStrikerPlayerId = nonStrikerId;
      _bowler.text = bowler['player_name'].toString(); _bowlerPlayerId = bowlerId;
      _lineupReady = true;
      _replacementPending = false;
    });
  }

  Future<void> _selectBowler() async {
    final bowlingSquad = _teamABatting ? _teamBSquad : _teamASquad;
    if (bowlingSquad.isEmpty) {
      _show('The bowling team has no squad players configured.');
      return;
    }
    String? selectedId = _bowlerPlayerId != null && bowlingSquad.any((p)=>p['id'].toString()==_bowlerPlayerId)
        ? _bowlerPlayerId
        : bowlingSquad.first['id'].toString();
    final chosenId = await showDialog<String>(context: context, builder: (ctx)=>StatefulBuilder(builder:(ctx,setDialogState)=>AlertDialog(
      title: const Text('Select Bowler'),
      content: DropdownButtonFormField<String>(
        value: selectedId,
        decoration: const InputDecoration(labelText: 'Bowler *'),
        items: bowlingSquad.map((p)=>DropdownMenuItem(value:p['id'].toString(),child:Text(p['player_name'].toString()))).toList(),
        onChanged:(v)=>setDialogState(()=>selectedId=v),
      ),
      actions: [TextButton(onPressed:()=>Navigator.pop(ctx,null),child:const Text('Cancel')),FilledButton(onPressed:selectedId==null?null:()=>Navigator.pop(ctx,selectedId),child:const Text('Select'))],
    )));
    if (chosenId==null || !mounted) return;
    final player=bowlingSquad.firstWhere((p)=>p['id'].toString()==chosenId);
    setState(() { _bowlerPlayerId=chosenId; _bowler.text=player['player_name'].toString(); });
  }

  Future<void> _selectReplacementForDismissal(Map<String, dynamic> event) async {
    final dismissedId = event['dismissed_batter_player_id']?.toString();
    final dismissedName = (event['dismissed_batter_name'] ?? '').toString();
    if (dismissedId == null || dismissedId.isEmpty) {
      _show('Choose the dismissed batter and replacement before continuing scoring.');
      return;
    }
    final battingSquad = _teamABatting ? _teamASquad : _teamBSquad;
    final alreadyDismissed = _events.where((e)=>e['is_wicket']==true)
        .map((e)=>e['dismissed_batter_player_id']?.toString()).whereType<String>().toSet();
    final currentIds = {_strikerPlayerId, _nonStrikerPlayerId};
    final available = battingSquad.where((p) {
      final id=p['id'].toString();
      return !alreadyDismissed.contains(id) && (!currentIds.contains(id) || id==dismissedId);
    }).toList();
    if (available.isEmpty) {
      _show('No eligible replacement remains in this squad. Add the remaining players to the team squad.');
      return;
    }
    String? replacementId = available.first['id'].toString();
    final chosenId = await showDialog<String>(context: context, barrierDismissible: false,
      builder: (ctx)=>StatefulBuilder(builder:(ctx,setDialogState)=>AlertDialog(
        title: const Text('Select New Batsman'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Dismissed: $dismissedName'),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: replacementId,
            decoration: const InputDecoration(labelText: 'Replacement batsman *'),
            items: available.map((p)=>DropdownMenuItem(value:p['id'].toString(),child:Text(p['player_name'].toString()))).toList(),
            onChanged:(v)=>setDialogState(()=>replacementId=v),
          ),
        ]),
        actions: [
          TextButton(onPressed:()=>Navigator.pop(ctx,null),child:const Text('Cancel')),
          FilledButton(onPressed:replacementId==null?null:()=>Navigator.pop(ctx,replacementId),child:const Text('Confirm')),
        ],
      )));
    if (chosenId == null || !mounted) return;
    final replacement=available.firstWhere((p)=>p['id'].toString()==chosenId);
    setState(() {
      if (_strikerPlayerId==dismissedId) { _strikerPlayerId=chosenId; _striker.text=replacement['player_name'].toString(); }
      else if (_nonStrikerPlayerId==dismissedId) { _nonStrikerPlayerId=chosenId; _nonStriker.text=replacement['player_name'].toString(); }
      else { _show('Dismissed batter could not be matched to the active pair.'); }
    });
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
    bool wicket = false, int penalty = 0, String? wicketType, bool? superBallDelivery,
    bool boundary = false, String? note, String? dismissedBatterId, String? dismissedBatterName}) async {
    if (_busy) return;
    if (_replacementPending) {
      _show('Select the new batsman after the wicket before scoring again.');
      return;
    }
    if (!_lineupReady || _strikerPlayerId == null || _nonStrikerPlayerId == null || _bowlerPlayerId == null) {
      _show('Select opening players or replacement batsman before scoring.');
      return;
    }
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
        note: note ?? (boundary ? 'boundary_$runs' : null),
        strikerPlayerId: _strikerPlayerId,
        nonStrikerPlayerId: _nonStrikerPlayerId,
        bowlerPlayerId: _bowlerPlayerId,
        dismissedBatterPlayerId: dismissedBatterId,
        dismissedBatterName: dismissedBatterName,
      );
      final data = await _service.getBallEvents(widget.matchId, _innings, isSuperOver: _isSuperOver);
      if (mounted && wicket && _wickets < _maxWickets) setState(() => _replacementPending = true);
      final isLegalDelivery = !['wide', 'no_ball'].contains(extra);
      // Penalty deductions affect the team total, not the physical runs completed for strike rotation.
      final deliveryRuns = actualRuns + extras;
      final legalBallCount = data.where((event) =>
          !['wide', 'no_ball'].contains(event['extra_type'])).length;
      final rotateForRuns = deliveryRuns.isOdd;
      final rotateAtOverEnd = isLegalDelivery && legalBallCount > 0 && legalBallCount % 6 == 0;
      if (rotateForRuns != rotateAtOverEnd) {
        final oldStriker = _striker.text;
        _striker.text = _nonStriker.text;
        _nonStriker.text = oldStriker;
        final oldStrikerId = _strikerPlayerId;
        _strikerPlayerId = _nonStrikerPlayerId;
        _nonStrikerPlayerId = oldStrikerId;
      }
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

  Future<String?> _selectWicketType() async {
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Select dismissal'),
        content: const Text('Choose how the batter was dismissed.'),
        actions: [
          for (final item in [
            ('Bowled', 'bowled'), ('Caught', 'caught'), ('LBW', 'lbw'),
            ('Stumped', 'stumped'), ('Hit wicket', 'hit_wicket'),
            ('Run out', 'run_out'), ('Obstructing the field', 'obstructing_field'),
            ('Hit the ball twice', 'hit_ball_twice'),
          ])
            TextButton(onPressed: () => Navigator.pop(context, item.$2), child: Text(item.$1)),
        ],
      ),
    );
  }

  Future<void> _wicket() async {
    final dismissal = await _selectWicketType();
    if (dismissal == null || !mounted) return;
    final outId = await showDialog<String>(context: context, builder: (ctx)=>AlertDialog(
      title: const Text('Select dismissed batsman'),
      content: const Text('Choose which batter is out.'),
      actions: [
        TextButton(onPressed:()=>Navigator.pop(ctx,_strikerPlayerId), child:Text('Striker: ${_striker.text}')),
        TextButton(onPressed:()=>Navigator.pop(ctx,_nonStrikerPlayerId), child:Text('Non-striker: ${_nonStriker.text}')),
      ],
    ));
    if (outId==null || !mounted) return;
    final outPlayer = (_teamABatting ? _teamASquad : _teamBSquad).firstWhere((p)=>p['id'].toString()==outId);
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
        wicketType: dismissal,
        superBallDelivery: true,
        dismissedBatterId: outId,
        dismissedBatterName: outPlayer['player_name'].toString(),
      );
      if (_events.isNotEmpty && _events.last['is_wicket']==true && _wickets < _maxWickets) await _selectReplacementForDismissal(_events.last);
      return;
    }

    await _record(wicket: true, wicketType: dismissal, superBallDelivery: false, dismissedBatterId: outId, dismissedBatterName: outPlayer['player_name'].toString());
    if (_events.isNotEmpty && _events.last['is_wicket']==true && _wickets < _maxWickets) await _selectReplacementForDismissal(_events.last);
  }

  Future<void> _outWithPenalty() async {
    if (!widget.outPenaltyEnabled || _busy) return;
    final dismissal = await _selectWicketType();
    if (dismissal == null || !mounted) return;
    final deduction = await _selectPenaltyRuns(
      title: 'Out with Penalty',
      prompt: 'Select 1–6 runs to deduct from the team total.',
    );
    if (deduction == null || !mounted) return;
    final outId = await showDialog<String>(context: context, builder: (ctx)=>AlertDialog(
      title: const Text('Select dismissed batsman'), content: const Text('Choose which batter is out.'),
      actions: [TextButton(onPressed:()=>Navigator.pop(ctx,_strikerPlayerId),child:Text('Striker: ${_striker.text}')),TextButton(onPressed:()=>Navigator.pop(ctx,_nonStrikerPlayerId),child:Text('Non-striker: ${_nonStriker.text}'))],
    ));
    if (outId==null || !mounted) return;
    final outPlayer = (_teamABatting ? _teamASquad : _teamBSquad).firstWhere((p)=>p['id'].toString()==outId);
    await _record(wicket: true, penalty: deduction, wicketType: dismissal, superBallDelivery: false, dismissedBatterId: outId, dismissedBatterName: outPlayer['player_name'].toString());
    if (_events.isNotEmpty && _events.last['is_wicket']==true && _wickets < _maxWickets) await _selectReplacementForDismissal(_events.last);
  }

  Future<void> _manualRuns(int amount) async {
    await _record(runs: amount, note: 'manual_run_entry');
  }

  Future<void> _selectByeRuns(String type) async {
    final amount = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(type == 'bye' ? 'Bye runs' : 'Leg Bye runs'),
        content: const Text('Select the completed runs to add to the team total.'),
        actions: [for (int n = 1; n <= 7; n++)
          TextButton(onPressed: () => Navigator.pop(context, n), child: Text('$n'))],
      ),
    );
    if (amount == null || !mounted) return;
    await _record(extra: type, extras: amount);
  }

  Future<void> _openMoreOptions() async {
    final choice = await showModalBottomSheet<String>(context: context, builder: (context) => SafeArea(child: Wrap(children: [
      ListTile(leading: const Icon(Icons.swap_horiz), title: const Text('Swap strike'), onTap: () => Navigator.pop(context, 'swap')),
      if (widget.superBallEnabled) ListTile(leading: const Icon(Icons.bolt), title: const Text('Toggle Super Ball'), onTap: () => Navigator.pop(context, 'superball')),
      ListTile(leading: const Icon(Icons.change_circle_outlined), title: const Text('Change innings'), onTap: () => Navigator.pop(context, 'innings')),
      ListTile(leading: const Icon(Icons.flag), title: const Text('Finish match'), onTap: () => Navigator.pop(context, 'finish')),
    ])));
    if (!mounted || choice == null) return;
    if (choice == 'swap') { final old = _striker.text; _striker.text = _nonStriker.text; _nonStriker.text = old; final oldId = _strikerPlayerId; _strikerPlayerId = _nonStrikerPlayerId; _nonStrikerPlayerId = oldId; setState(() {}); }
    else if (choice == 'superball') setState(() => _superBall = !_superBall);
    else if (choice == 'innings') await _changeInnings();
    else if (choice == 'finish') await _finishMatch();
  }

  Future<void> _openBallOptions() async {
    final choice = await showDialog<String>(context: context, builder: (context) => AlertDialog(
      title: const Text('Ball options'), content: const Text('Choose how to record the next delivery.'),
      actions: [TextButton(onPressed: () => Navigator.pop(context, 'dot'), child: const Text('Dot ball')),
        if (widget.superBallEnabled) TextButton(onPressed: () => Navigator.pop(context, 'super'), child: const Text('Super Ball')),
        TextButton(onPressed: () => Navigator.pop(context, 'normal'), child: const Text('Normal ball'))],
    ));
    if (!mounted || choice == null) return;
    if (choice == 'dot') await _record(runs: 0, superBallDelivery: false);
    else if (choice == 'super') setState(() => _superBall = true);
    else if (choice == 'normal') setState(() => _superBall = false);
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
        content: const Text('Regular match is tied. The team that batted second in the regular match bats first in this Super Over. Super Over stats and NRR are kept separate.'),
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
      // ICC procedure: the side that batted second in the regular match bats first.
      _teamABatting = false;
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
        // Only the currently active round can decide the match. A round is
        // complete once both its innings (odd/even pair) have recorded balls.
        final roundStart = 5 + ((_innings - 5) ~/ 2) * 2;
        if (_innings.isOdd) {
          _show('Both innings of this Super Over round must be completed first.');
          return;
        }
        final first = await _service.getBallEvents(widget.matchId, roundStart, isSuperOver: true);
        final second = await _service.getBallEvents(widget.matchId, roundStart + 1, isSuperOver: true);
        if (first.isEmpty || second.isEmpty) {
          _show('Both teams must bat in this Super Over round before finishing.');
          return;
        }
        int score(List<Map<String, dynamic>> events) => events.fold<int>(
            0, (sum, e) => sum + (e['batter_runs'] as int? ?? 0) +
                (e['extra_runs'] as int? ?? 0) - (e['penalty_runs'] as int? ?? 0));
        if (score(first) == score(second)) {
          _show('Super Over is tied. Start the next Super Over round; the match cannot be finalized yet.');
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
    final maxInnings = widget.inningsPerTeam * 2;
    if (!_isSuperOver && _innings >= maxInnings) {
      _show('Maximum $maxInnings innings reached for this match.');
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
      if (_isSuperOver) {
        // Batting order alternates by round: previous round's second side
        // bats first, then the other side. In round one, Team B bats first.
        final round = ((_innings - 5) ~/ 2) + 1;
        final firstInRoundIsTeamA = round.isEven;
        final firstInningOfRound = _innings.isOdd;
        _teamABatting = firstInningOfRound
            ? firstInRoundIsTeamA
            : !firstInRoundIsTeamA;
      } else {
        _teamABatting = !_teamABatting;
      }
      _events = [];
      _superBall = false;
    });
    await _load();
    if (mounted && _events.isEmpty) await _chooseOpeningLineup();
  }

  @override
  void initState() {
    super.initState();
    // Super Ball rules may be enabled for the match, but apply only when the scorer toggles this ball on.
    _superBall = false;
    _teamABatting = widget.initialTeamABatting;
    _prepareLineup();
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
          TextField(controller: _striker, readOnly: true, decoration: const InputDecoration(labelText: 'Striker')),
          TextField(controller: _nonStriker, readOnly: true, decoration: InputDecoration(
            labelText: 'Non-striker',
            helperText: 'Use the swap button to make this batter striker',
            suffixIcon: IconButton(
              tooltip: 'Swap strike',
              icon: const Icon(Icons.swap_horiz, color: Color(0xFF087F5B)),
              onPressed: _busy ? null : () {
                final oldStriker = _striker.text;
                _striker.text = _nonStriker.text;
                _nonStriker.text = oldStriker;
                final oldStrikerId = _strikerPlayerId;
                _strikerPlayerId = _nonStrikerPlayerId;
                _nonStrikerPlayerId = oldStrikerId;
                setState(() {});
              },
            ),
          )),
          TextField(controller: _bowler, readOnly: true, onTap: _selectBowler, decoration: const InputDecoration(labelText: 'Bowler', suffixIcon: Icon(Icons.edit))),
        ]))),
        if (widget.superBallEnabled)
          SwitchListTile(title: const Text('Super Ball'), subtitle: const Text('Runs scored on this ball will be doubled'),
            value: _superBall, onChanged: (v) => setState(() => _superBall = v)),
        Card(color: const Color(0xFFFF9800), child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
          const Text('SCORING KEYPAD', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
          const SizedBox(height: 10),
          GridView.count(crossAxisCount: 5, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 1.35, mainAxisSpacing: 6, crossAxisSpacing: 6, children: [
              for (final n in [1, 2, 3, 4, 6])
                ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: Colors.orange.shade100, foregroundColor: Colors.black),
                  onPressed: _busy ? null : () => _record(runs: n, boundary: n == 4 || n == 6),
                  child: Text('$n', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
              for (final item in [('LB', 'leg_bye'), ('Bye', 'bye'), ('Wide', 'wide'), ('NB', 'no_ball'), ('•', 'dot')])
                ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: Colors.orange.shade100, foregroundColor: Colors.black),
                  onPressed: _busy ? null : () {
                    if (item.$2 == 'wide' || item.$2 == 'no_ball') _extra(item.$2);
                    else if (item.$2 == 'bye' || item.$2 == 'leg_bye') _selectByeRuns(item.$2);
                    else _record(runs: 0, superBallDelivery: false);
                  }, child: Text(item.$1, style: const TextStyle(fontWeight: FontWeight.bold))),
              ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: Colors.orange.shade200, foregroundColor: Colors.black),
                onPressed: _busy ? null : _openMoreOptions, child: const Text('More')),
              ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: Colors.orange.shade200, foregroundColor: Colors.black),
                onPressed: _busy ? null : _openBallOptions, child: const Icon(Icons.sports_cricket)),
              ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: Colors.orange.shade200, foregroundColor: Colors.black),
                onPressed: _busy ? null : () async {
                  final amount = await showDialog<int>(context: context, builder: (context) => AlertDialog(
                    title: const Text('Manual total runs'),
                    content: const Text('Select 4, 5, 6 or 7 runs. This does not count as a boundary.'),
                    actions: [for (final n in [4, 5, 6, 7]) TextButton(onPressed: () => Navigator.pop(context, n), child: Text('$n'))],
                  ));
                  if (amount != null && mounted) await _manualRuns(amount);
                }, child: const Text('4 5 6 7')),
              ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: Colors.orange.shade200, foregroundColor: Colors.black),
                onPressed: _busy || _events.isEmpty ? null : _undoLastBall, child: const Text('Undo')),
              ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade700, foregroundColor: Colors.white),
                onPressed: _busy ? null : _wicket, child: const Text('Out')),
            ]),
          if (widget.outPenaltyEnabled) Padding(padding: const EdgeInsets.only(top: 8), child: ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.deepOrange.shade800, foregroundColor: Colors.white),
            onPressed: _busy ? null : _outWithPenalty, child: const Text('Out with Penalty'))),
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
