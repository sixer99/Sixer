import 'package:flutter/material.dart';
import '../services/supabase_tournament_service.dart';
import '../services/supabase_match_service.dart';
import 'reports_screen.dart';
import '../services/supabase_team_group_service.dart';

class PointsTableScreen extends StatefulWidget {
  const PointsTableScreen({super.key});

  @override
  State<PointsTableScreen> createState() => _PointsTableScreenState();
}

class _PointsTableScreenState extends State<PointsTableScreen> {
  final _tournamentService = SupabaseTournamentService();
  final _matchService = SupabaseMatchService();
  final _teamService = SupabaseTeamGroupService();
  List<Map<String, dynamic>> _tournaments = [];
  List<Map<String, dynamic>> _table = [];
  String? _selectedTournament;
  bool _loading = true;
  String? _error;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final tournaments = await _tournamentService.getTournaments();
      if (!mounted) return;
      _tournaments = tournaments;
      _selectedTournament ??= tournaments.isEmpty ? null : tournaments.first['tournamentId'].toString();
      if (_selectedTournament == null) {
        setState(() { _table = []; _loading = false; });
        return;
      }
      final teams = await _teamService.getTeams(_selectedTournament!);
      final matches = await _matchService.getMatches(_selectedTournament!);
      final rows = <String, Map<String, dynamic>>{
        for (final team in teams)
          team['teamId'].toString(): {
            'team': team['teamName'].toString(), 'played': 0, 'won': 0, 'lost': 0,
            'tied': 0, 'nr': 0, 'points': 0, 'runsFor': 0, 'ballsFor': 0, 'runsAgainst': 0, 'ballsAgainst': 0, 'history': <Map<String, dynamic>>[],
          }
      };
      for (final match in matches.where((m) => m['is_friendly'] != true && ['completed', 'abandoned'].contains(m['status']))) {
        if (match['status'] == 'abandoned') {
          final a = match['team_a_id'].toString();
          final b = match['team_b_id'].toString();
          if (rows.containsKey(a) && rows.containsKey(b)) {
            final matchDate = DateTime.tryParse(match['created_at']?.toString() ?? '');
            for (final id in [a, b]) {
              final opponentId = id == a ? b : a;
              rows[id]!['history'].add({'date': matchDate, 'opponent': rows[opponentId]!['team'], 'result': 'NR', 'score': 'No Result'});
              rows[id]!['played'] = rows[id]!['played'] + 1;
              rows[id]!['nr'] = rows[id]!['nr'] + 1;
              rows[id]!['points'] = rows[id]!['points'] + 1;
            }
          }
          continue;
        }
        final scores = <String, Map<String, int>>{};
        final inningsScores = <int, Map<String, Map<String, int>>>{};
        final inningsPerTeam = match['innings_per_team'] as int? ?? 1;
        for (var innings = 1; innings <= inningsPerTeam * 2; innings++) {
          final events = await _matchService.getBallEvents(match['id'].toString(), innings);
          if (events.isEmpty) continue;
          final inning = <String, Map<String, int>>{};
          for (final event in events) {
            final batId = event['batting_team_id'].toString();
            final runs = (event['batter_runs'] as int? ?? 0) + (event['extra_runs'] as int? ?? 0) - (event['penalty_runs'] as int? ?? 0);
            final legal = event['counts_as_legal_ball'] == true;
            final bat = inning.putIfAbsent(batId, () => {'runs': 0, 'balls': 0, 'wickets': 0});
            bat['runs'] = bat['runs']! + runs;
            if (legal) bat['balls'] = bat['balls']! + 1;
            if (event['is_wicket'] == true) bat['wickets'] = bat['wickets']! + 1;
          }
          inningsScores[innings] = inning;
        }
        final allocatedBalls = ((match['overs_per_innings'] as int? ?? 0) * 6);
        for (final inning in inningsScores.values) {
          for (final entry in inning.entries) {
            final id = entry.key;
            final inningScore = entry.value;
            final row = scores.putIfAbsent(id, () => {'runs': 0, 'balls': 0});
            row['runs'] = row['runs']! + inningScore['runs']!;
            // For NRR, an innings ending all out is charged the full allocated overs.
            final balls = inningScore['wickets']! >= (match['wickets_limit'] as int? ?? 10) && allocatedBalls > 0
                ? allocatedBalls
                : inningScore['balls']!;
            row['balls'] = row['balls']! + balls;
          }
        }
        final superOverScores = <String, int>{};
        // Evaluate each Super Over round independently; only the first round
        // that breaks the tie decides the match. Super Over totals do not enter NRR.
        for (var roundStart = 5; ; roundStart += 2) {
          final first = await _matchService.getBallEvents(
            match['id'].toString(), roundStart, isSuperOver: true);
          final second = await _matchService.getBallEvents(
            match['id'].toString(), roundStart + 1, isSuperOver: true);
          if (first.isEmpty || second.isEmpty) break;
          int roundScore(List<Map<String, dynamic>> events) => events.fold<int>(
              0, (sum, event) => sum + (event['batter_runs'] as int? ?? 0) +
                  (event['extra_runs'] as int? ?? 0) - (event['penalty_runs'] as int? ?? 0));
          final firstTeam = first.first['batting_team_id'].toString();
          final secondTeam = second.first['batting_team_id'].toString();
          final firstRuns = roundScore(first);
          final secondRuns = roundScore(second);
          superOverScores[firstTeam] = firstRuns;
          superOverScores[secondTeam] = secondRuns;
          if (firstRuns != secondRuns) break;
        }
        final a = match['team_a_id'].toString();
        final b = match['team_b_id'].toString();
        if (!rows.containsKey(a) || !rows.containsKey(b)) continue;
        final aScore = scores[a]?['runs'] ?? 0;
        final bScore = scores[b]?['runs'] ?? 0;
        var targetResultOverride=0;
        if(match['result_type']=='walkover'){
          final walkoverWinner=match['walkover_winner_team_id']?.toString();
          if(walkoverWinner==a)targetResultOverride=1;
          else if(walkoverWinner==b)targetResultOverride=-1;
        }
        if(targetResultOverride==0 && inningsPerTeam==1){
          final correctedTarget=await _matchService.getTargetCorrection(match['id'].toString(),2);
          if(correctedTarget!=null){
            final secondInningsEvents=await _matchService.getBallEvents(match['id'].toString(),2,isSuperOver:false);
            if(secondInningsEvents.isNotEmpty){
              final chasingId=secondInningsEvents.first['batting_team_id'].toString();
              final otherId=chasingId==a?b:a;
              final chasingRuns=scores[chasingId]?['runs']??0;
              if(chasingRuns>=correctedTarget){final winnerId=chasingId;targetResultOverride=winnerId==a?1:-1;}
              else if(chasingRuns==correctedTarget-1){
                final superA=superOverScores[a]??0,superB=superOverScores[b]??0;
                targetResultOverride=superA==superB?2:(superA>superB?1:-1);
              }else{final winnerId=otherId;targetResultOverride=winnerId==a?1:-1;}
            }
          }
        }
        for (final id in [a, b]) {
          rows[id]!['played'] = rows[id]!['played'] + 1;
          // Knockout fixtures count toward played/won/lost/points, but not group-stage NRR.
          final stage = (match['match_stage'] ?? 'Group').toString().toLowerCase();
          final isGroupMatch = stage == 'group';
          if (isGroupMatch) {
            rows[id]!['runsFor'] = rows[id]!['runsFor'] + (scores[id]?['runs'] ?? 0);
            rows[id]!['ballsFor'] = rows[id]!['ballsFor'] + (scores[id]?['balls'] ?? 0);
            final opponent = id == a ? b : a;
            rows[id]!['runsAgainst'] = rows[id]!['runsAgainst'] + (scores[opponent]?['runs'] ?? 0);
            rows[id]!['ballsAgainst'] = rows[id]!['ballsAgainst'] + (scores[opponent]?['balls'] ?? 0);
          }
          final aResult = targetResultOverride == 2
              ? 0
              : targetResultOverride != 0
                  ? targetResultOverride
                  : aScore == bScore
                  ? (superOverScores[a] ?? 0).compareTo(superOverScores[b] ?? 0)
                  : aScore.compareTo(bScore);
          if (aResult == 0) {
            rows[id]!['tied'] = rows[id]!['tied'] + 1;
            rows[id]!['points'] = rows[id]!['points'] + 1;
          } else if ((id == a && aResult > 0) || (id == b && aResult < 0)) {
            rows[id]!['won'] = rows[id]!['won'] + 1;
            rows[id]!['points'] = rows[id]!['points'] + 2;
          } else {
            rows[id]!['lost'] = rows[id]!['lost'] + 1;
          }
          final opponentId = id == a ? b : a;
          final resultLabel = aResult == 0 ? 'Tie' : (((id == a && aResult > 0) || (id == b && aResult < 0)) ? 'Win' : 'Loss');
          final matchDate = DateTime.tryParse(match['created_at']?.toString() ?? '');
          rows[id]!['history'].add({'date': matchDate, 'opponent': rows[opponentId]!['team'], 'result': resultLabel, 'score': '${scores[id]?['runs'] ?? 0} - ${scores[opponentId]?['runs'] ?? 0}'});
        }
      }
      final result = rows.values.toList();
      double nrr(Map<String, dynamic> row) {
        final forBalls = row['ballsFor'] as int;
        final againstBalls = row['ballsAgainst'] as int;
        final forRate = forBalls == 0 ? 0.0 : (row['runsFor'] as int) / (forBalls / 6.0);
        final againstRate = againstBalls == 0 ? 0.0 : (row['runsAgainst'] as int) / (againstBalls / 6.0);
        return forRate - againstRate;
      }
      result.sort((a, b) {
        final pointsCompare = (b['points'] as int).compareTo(a['points'] as int);
        return pointsCompare != 0 ? pointsCompare : nrr(b).compareTo(nrr(a));
      });
      if (mounted) setState(() { _table = result; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  String _nrr(Map<String, dynamic> row) {
    final f = row['ballsFor'] as int, a = row['ballsAgainst'] as int;
    final fr = f == 0 ? 0.0 : (row['runsFor'] as int) / (f / 6.0);
    final ar = a == 0 ? 0.0 : (row['runsAgainst'] as int) / (a / 6.0);
    final value = fr - ar;
    return value >= 0 ? '+${value.toStringAsFixed(3)}' : value.toStringAsFixed(3);
  }

  Widget _stat(String label, dynamic value) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text('$label ', style: const TextStyle(color: Colors.grey, fontWeight: FontWeight.w600)),
      Text(value.toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
    ]);
  }

  void _showMatchHistory(Map<String, dynamic> row) {
    final history = (row['history'] as List).cast<Map<String, dynamic>>();
    showDialog<void>(context: context, builder: (context) => AlertDialog(
      title: Text('${row['team']} - Match History'),
      content: SizedBox(width: 420, child: history.isEmpty
        ? const Text('No completed or abandoned matches yet.')
        : ListView.separated(shrinkWrap: true, itemCount: history.length, separatorBuilder: (_, __) => const Divider(), itemBuilder: (context, index) {
          final item = history[index];
          final date = item['date'] as DateTime?;
          final dateText = date == null ? 'Date unavailable' : '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
          final result = item['result'].toString();
          final color = result == 'Win' ? Colors.green : result == 'Loss' ? Colors.red : Colors.orange;
          return ListTile(dense: true, contentPadding: EdgeInsets.zero,
            title: Text('vs ${item['opponent']}'), subtitle: Text('$dateText  •  ${item['score']}'),
            trailing: Text(result, style: TextStyle(color: color, fontWeight: FontWeight.bold)));
        })),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    ));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Points Table'), backgroundColor: const Color(0xFF087F5B), foregroundColor: Colors.white,
      actions: [
        IconButton(tooltip:'Reports & Downloads',icon:const Icon(Icons.analytics),onPressed:_selectedTournament==null?null:(){final tournament=_tournaments.firstWhere((t)=>t['tournamentId'].toString()==_selectedTournament);Navigator.push(context,MaterialPageRoute(builder:(_)=>ReportsScreen(tournamentId:_selectedTournament!,tournamentName:tournament['tournamentName'].toString())));}),
        IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
      ]),
    body: _loading ? const Center(child: CircularProgressIndicator())
      : _error != null ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text('Unable to calculate standings.\n$_error', textAlign: TextAlign.center)))
      : _tournaments.isEmpty ? const Center(child: Text('Create a tournament first.'))
      : Column(children: [
        Padding(padding: const EdgeInsets.all(16), child: DropdownButtonFormField<String>(
          value: _selectedTournament, decoration: const InputDecoration(labelText: 'Tournament', border: OutlineInputBorder()),
          items: _tournaments.map((t) => DropdownMenuItem<String>(value: t['tournamentId'].toString(), child: Text(t['tournamentName'].toString()))).toList(),
          onChanged: (v) { if (v != null) { _selectedTournament = v; _load(); } })),
        if (_table.isEmpty) const Expanded(child: Center(child: Text('Add teams to this tournament to build the points table.')))
        else Expanded(child: LayoutBuilder(builder: (context, constraints) {
          if (constraints.maxWidth < 700) {
            return ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              itemCount: _table.length,
              itemBuilder: (context, index) {
                final row = _table[index];
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _showMatchHistory(row),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          CircleAvatar(radius: 16, child: Text('${index + 1}')),
                          const SizedBox(width: 10),
                          Expanded(child: Text(row['team'].toString(),
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                          Text('${row['points']} Pts',
                            style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF087F5B))),
                        ]),
                        const Divider(height: 20),
                        Wrap(spacing: 16, runSpacing: 8, children: [
                          _stat('P', row['played']), _stat('W', row['won']),
                          _stat('L', row['lost']), _stat('T', row['tied']),
                          _stat('NR', row['nr']), _stat('NRR', _nrr(row)),
                        ]),
                      ]),
                    ),
                  ),
                );
              },
            );
          }
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: const [DataColumn(label: Text('Team')), DataColumn(label: Text('P')),
                DataColumn(label: Text('W')), DataColumn(label: Text('L')), DataColumn(label: Text('T')),
                DataColumn(label: Text('NR')), DataColumn(label: Text('Pts')), DataColumn(label: Text('NRR'))],
              rows: [for (final row in _table) DataRow(cells: [
                DataCell(Text(row['team'].toString()), onTap: () => _showMatchHistory(row)),
                DataCell(Text(row['played'].toString())), DataCell(Text(row['won'].toString())),
                DataCell(Text(row['lost'].toString())), DataCell(Text(row['tied'].toString())),
                DataCell(Text(row['nr'].toString())), DataCell(Text(row['points'].toString())),
                DataCell(Text(_nrr(row))),
              ])],
            ),
          );
        })),
      ]),
  );
}
