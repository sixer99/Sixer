import 'package:flutter/material.dart';
import '../services/supabase_match_service.dart';
import '../services/supabase_team_group_service.dart';
import 'live_scoring_screen.dart';

class CreateMatchScreen extends StatefulWidget {
  final String tournamentId;
  final String tournamentName;
  final bool isFriendlyMode;

  const CreateMatchScreen({
    super.key,
    required this.tournamentId,
    required this.tournamentName,
    this.isFriendlyMode = false,
  });

  @override
  State<CreateMatchScreen> createState() => _CreateMatchScreenState();
}

class _CreateMatchScreenState extends State<CreateMatchScreen> {
  final _teamService = SupabaseTeamGroupService();
  final _matchService = SupabaseMatchService();
  final _venueController = TextEditingController();
  DateTime? _matchDate;
  final _wicketsLimitController = TextEditingController(text: '10');
  final _oversController = TextEditingController(text: '10');
  late Future<List<Map<String, dynamic>>> _teams;
  String? _teamA;
  String? _teamB;
  String _tossWinner = 'A';
  String _tossDecision = 'bat';
  String _format = 'T10';
  String _matchStage = 'Group';
  int _overs = 10;
  int _inningsPerTeam = 1;
  bool _superBall = false;
  bool _outPenalty = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _teams = _teamService.getTeams(widget.tournamentId);
  }

  void _message(String text, {bool success = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(text),
      backgroundColor: success ? Colors.green : Colors.red,
    ));
  }

  Future<void> _saveMatch() async {
    if (_teamA == null || _teamB == null) {
      _message('Please select both teams.');
      return;
    }
    if (_teamA == _teamB) {
      _message('Please select two different teams.');
      return;
    }
    final wicketsLimit=int.tryParse(_wicketsLimitController.text.trim());
    if(wicketsLimit==null || wicketsLimit<1){_message('All Out Wickets must be a positive number.');return;}
    final battingFirstTeamId=(_tossWinner=='A'&&_tossDecision=='bat')||(_tossWinner=='B'&&_tossDecision=='bowl')?_teamA!:_teamB!;
    setState(() => _saving = true);
    try {
      final id = await _matchService.createMatch(
        tournamentId: widget.tournamentId,
        teamAId: _teamA!,
        teamBId: _teamB!,
        format: _format,
        oversPerInnings: _overs,
        inningsPerTeam: _inningsPerTeam,
        matchName: '',
        matchStage: widget.isFriendlyMode ? 'Friendly' : _matchStage,
        isFriendly: widget.isFriendlyMode,
        matchDate: _matchDate,
        venue: _venueController.text,
        superBallEnabled: _superBall,
        outPenaltyEnabled: _outPenalty,
        tossWinnerTeamId: _tossWinner == 'A' ? _teamA! : _teamB!,
        tossDecision: _tossDecision,
        battingFirstTeamId: battingFirstTeamId,
        wicketsLimit: wicketsLimit,
      );
      final teams = await _teams;
      final teamA = teams.firstWhere((t) => t['teamId'].toString() == _teamA);
      final teamB = teams.firstWhere((t) => t['teamId'].toString() == _teamB);
      if (!mounted) return;
      await Navigator.push(context, MaterialPageRoute(builder: (_) => LiveScoringScreen(
        matchId: id,
        teamAId: _teamA!,
        teamBId: _teamB!,
        teamAName: teamA['teamName'].toString(),
        teamBName: teamB['teamName'].toString(),
        oversLimit: _overs,
        inningsPerTeam: _inningsPerTeam,
        matchFormat: _format,
        wicketsLimit: wicketsLimit,
        superBallEnabled: _superBall,
        outPenaltyEnabled: _outPenalty,
        initialTeamABatting: battingFirstTeamId==_teamA,
      )));
    } catch (e) {
      _message('Unable to save match: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _venueController.dispose();
    _wicketsLimitController.dispose();
    _oversController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        title: Text(widget.isFriendlyMode ? 'Create Friendly Match' : 'Create Match'),
        backgroundColor: const Color(0xFF087F5B),
        foregroundColor: Colors.white,
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _teams,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('Unable to load teams: ${snapshot.error}'));
          }
          final teams = snapshot.data ?? [];
          if (teams.length < 2) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Add at least two teams in Manage Teams before creating a match.',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 17)),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Teams', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: _teamA,
                    decoration: const InputDecoration(labelText: 'Team A', border: OutlineInputBorder()),
                    items: teams.map((t) => DropdownMenuItem<String>(
                      value: t['teamId'].toString(), child: Text(t['teamName'].toString()))).toList(),
                    onChanged: (v) => setState(() => _teamA = v),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: _teamB,
                    decoration: const InputDecoration(labelText: 'Team B', border: OutlineInputBorder()),
                    items: teams.map((t) => DropdownMenuItem<String>(
                      value: t['teamId'].toString(), child: Text(t['teamName'].toString()))).toList(),
                    onChanged: (v) => setState(() => _teamB = v),
                  ),
                ]),
              )),
              const SizedBox(height: 12),
              const SizedBox(height: 12),
              Card(child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(widget.tournamentName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  const Text('Match Details'),
                  const SizedBox(height: 16),
                  if (widget.isFriendlyMode) ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.calendar_month),
                      label: Text(_matchDate == null ? 'Match Date (optional)' : 'Date: ${_matchDate!.day.toString().padLeft(2, '0')}/${_matchDate!.month.toString().padLeft(2, '0')}/${_matchDate!.year}'),
                      onPressed: () async {
                        final selected = await showDatePicker(
                          context: context,
                          initialDate: _matchDate ?? DateTime.now(),
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2100),
                        );
                        if (selected != null) setState(() => _matchDate = selected);
                      },
                    ),
                    if (_matchDate != null)
                      Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => setState(() => _matchDate = null), child: const Text('Clear date'))),
                    const SizedBox(height: 12),
                    TextField(controller: _venueController, decoration: const InputDecoration(labelText: 'Venue (optional)', border: OutlineInputBorder())),
                  ],
                  const SizedBox(height: 12),
                  if (!widget.isFriendlyMode) DropdownButtonFormField<String>(
                    value: _matchStage,
                    decoration: const InputDecoration(labelText: 'Match Stage', border: OutlineInputBorder()),
                    items: const ['Group', 'Eliminator', 'Quarter Final', 'Semi Final', 'Final', 'Other Knockout']
                      .map((stage) => DropdownMenuItem(value: stage, child: Text(stage))).toList(),
                    onChanged: (v) => setState(() => _matchStage = v!),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: _format,
                    decoration: const InputDecoration(labelText: 'Match Format', border: OutlineInputBorder()),
                    items: const ['T6','T8','T10','T20','ODI','Test','Other']
                      .map((f) => DropdownMenuItem(value: f, child: Text(f))).toList(),
                    onChanged: (v) => setState(() {
                      _format = v!;
                      _overs = switch (v) {'T6' => 6, 'T8' => 8, 'T10' => 10, 'T20' => 20, 'ODI' => 50, 'Test' => 90, _ => _overs};
                      if (v != 'Other') {
                        _oversController.text = _overs.toString();
                      }
                    }),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _oversController,
                    enabled: _format == 'Other',
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Overs per innings',
                      hintText: 'Enter number of overs',
                      border: const OutlineInputBorder(),
                      helperText: _format == 'Other' ? 'Enter custom overs for Other format' : 'Locked for selected format',
                    ),
                    onChanged: (value) {
                      final parsed = int.tryParse(value);
                      if (parsed != null && parsed > 0) {
                        setState(() => _overs = parsed);
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  if (!widget.isFriendlyMode) DropdownButtonFormField<int>(
                    value: _inningsPerTeam,
                    decoration: const InputDecoration(labelText: 'Innings per team', border: OutlineInputBorder()),
                    items: const [1,2].map((n) => DropdownMenuItem(value: n, child: Text('$n innings'))).toList(),
                    onChanged: (v) => setState(() => _inningsPerTeam = v!),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _wicketsLimitController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'All Out Wickets (default 10)', hintText: 'e.g. 8, 10, 11, 12', border: OutlineInputBorder()),
                  ),
                ]),
              )),
              const SizedBox(height: 12),
              Card(child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Toss & Batting First', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: _tossWinner,
                    decoration: const InputDecoration(labelText: 'Toss Winner *', border: OutlineInputBorder()),
                    items: [
                      DropdownMenuItem(value: 'A', child: Text('Team A: ${teams.firstWhere((t)=>t['teamId'].toString()==_teamA,orElse:()=>teams.first)['teamName']}')),
                      DropdownMenuItem(value: 'B', child: Text('Team B: ${teams.firstWhere((t)=>t['teamId'].toString()==_teamB,orElse:()=>teams.last)['teamName']}')),
                    ],
                    onChanged: (v) => setState(() => _tossWinner = v ?? 'A'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: _tossDecision,
                    decoration: const InputDecoration(labelText: 'Toss Decision *', border: OutlineInputBorder()),
                    items: const [DropdownMenuItem(value: 'bat', child: Text('Batting')), DropdownMenuItem(value: 'bowl', child: Text('Bowling'))],
                    onChanged: (v) => setState(() => _tossDecision = v ?? 'bat'),
                  ),
                  const SizedBox(height: 8),
                  Text('Batting first: ${(_tossWinner == 'A' && _tossDecision == 'bat') || (_tossWinner == 'B' && _tossDecision == 'bowl') ? 'Team A' : 'Team B'}', style: const TextStyle(fontWeight: FontWeight.w600)),
                ]),
              )),
              const SizedBox(height: 12),
              Card(child: Column(children: [
                SwitchListTile(title: const Text('Super Ball Rules'), subtitle: const Text('Enable special super-ball scoring rules'),
                  value: _superBall, onChanged: (v) => setState(() => _superBall = v)),
                const Divider(height: 1),
                SwitchListTile(title: const Text('Out with Penalty'), subtitle: const Text('Enable run deduction for wickets'),
                  value: _outPenalty, onChanged: (v) => setState(() => _outPenalty = v)),
              ])),
              const SizedBox(height: 16),
              SizedBox(height: 52, child: ElevatedButton.icon(
                onPressed: _saving ? null : _saveMatch,
                icon: _saving ? const SizedBox(width: 18,height: 18,child: CircularProgressIndicator(strokeWidth: 2,color: Colors.white)) : const Icon(Icons.save),
                label: Text(_saving ? 'Saving...' : widget.isFriendlyMode ? 'Create Friendly Match' : 'Create Match'),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF087F5B), foregroundColor: Colors.white),
              )),
            ],
          );
        },
      ),
    );
  }
}
