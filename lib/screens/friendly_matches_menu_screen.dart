import 'package:flutter/material.dart';
import '../services/supabase_tournament_service.dart';
import 'create_match_screen.dart';

/// Friendly fixtures are scheduled with the teams already created under a tournament.
/// Friendly matches are tagged separately and excluded from tournament standings.
class FriendlyMatchesMenuScreen extends StatefulWidget {
  const FriendlyMatchesMenuScreen({super.key});

  @override
  State<FriendlyMatchesMenuScreen> createState() => _FriendlyMatchesMenuScreenState();
}

class _FriendlyMatchesMenuScreenState extends State<FriendlyMatchesMenuScreen> {
  final _service = SupabaseTournamentService();
  late Future<List<Map<String, dynamic>>> _tournamentsFuture;

  @override
  void initState() {
    super.initState();
    _tournamentsFuture = _service.getTournaments();
  }

  void _openFriendlyMatch(Map<String, dynamic> tournament) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => CreateMatchScreen(
      tournamentId: tournament['tournamentId'].toString(),
      tournamentName: tournament['tournamentName'].toString(),
      isFriendlyMode: true,
    )));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF4F6FA),
    appBar: AppBar(
      title: const Text('Friendly Matches Menu'),
      backgroundColor: const Color(0xFF087F5B),
      foregroundColor: Colors.white,
      actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: () => setState(() { _tournamentsFuture = _service.getTournaments(); }))],
    ),
    body: FutureBuilder<List<Map<String, dynamic>>>(
      future: _tournamentsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(20), child: Text('Unable to load tournaments: ${snapshot.error}')));
        final tournaments = snapshot.data ?? [];
        if (tournaments.isEmpty) return const Center(child: Text('Create a tournament and add its teams first.'));
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('Select a tournament to use its existing teams for a friendly match. Friendly results do not affect tournament points or NRR.'))),
            const SizedBox(height: 12),
            ...tournaments.map((t) => Card(
              child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.sports_cricket)),
                title: Text(t['tournamentName'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('Year: ${t['tournamentYear']} • Choose teams from this tournament'),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () => _openFriendlyMatch(t),
              ),
            )),
          ],
        );
      },
    ),
  );
}
