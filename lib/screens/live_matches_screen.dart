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

  Future<void> _openMatch(Map<String, dynamic> match) async {
    final teamAId = match['team_a_id'].toString();
    final teamBId = match['team_b_id'].toString();
    if (widget.readOnly) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => PublicMatchDetailsScreen(
        matchId: match['id'].toString(),
        teamAId: teamAId,
        teamBId: teamBId,
        teamAName: _teamNames[teamAId] ?? 'Team A',
        teamBName: _teamNames[teamBId] ?? 'Team B',
        matchFormat: (match['match_format'] ?? 'Other').toString(),
        matchStatus: (match['status'] ?? 'scheduled').toString(),
        oversLimit: match['overs_per_innings'] as int? ?? 10,
        inningsPerTeam: match['innings_per_team'] as int? ?? 1,
      )));
      if (mounted) _load();
      return;
    }
    await Navigator.push(context, MaterialPageRoute(builder: (_) => LiveScoringScreen(
      matchId: match['id'].toString(),
      teamAId: teamAId,
      teamBId: teamBId,
      teamAName: _teamNames[teamAId] ?? 'Team A',
      teamBName: _teamNames[teamBId] ?? 'Team B',
      oversLimit: match['overs_per_innings'] as int? ?? 10,
      inningsPerTeam: match['innings_per_team'] as int? ?? 1,
      superBallEnabled: match['super_ball_enabled'] == true,
      outPenaltyEnabled: match['out_penalty_enabled'] == true,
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
                                  trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                                  onTap: () => _openMatch(match),
                                ));
                              },
                            )),
                    ]),
    );
  }
}
