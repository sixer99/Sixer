
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'supabase_config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'screens/sixer_auth_screen.dart';
import 'screens/sixer_auth_gate.dart';

import 'firebase_options.dart';
import 'screens/create_tournament_screen.dart';
import 'screens/tournament_list_screen.dart';
import 'screens/friendly_matches_menu_screen.dart';
import 'screens/match_results_screen.dart';
import 'screens/live_matches_screen.dart';
import 'screens/points_table_screen.dart';
import 'screens/public_match_details_screen.dart';
import 'services/supabase_tournament_service.dart';
import 'services/supabase_match_service.dart';
import 'services/supabase_team_group_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  await SupabaseConfig.initialize();

  runApp(const SixerApp());
}

class SixerApp extends StatelessWidget {
  const SixerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Sixer Cricket',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF087F5B),
        ),
        useMaterial3: true,
      ),
      home: const SixerAuthGate(
        publicHome: SixerPublicHomePage(),
        managementHome: SixerHomePage(),
      ),
    );
  }
}

class SixerPublicHomePage extends StatelessWidget {
  const SixerPublicHomePage({super.key});

  void _open(BuildContext context, Widget page) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF087F5B),
        foregroundColor: Colors.white,
        title: const Text('SIXER', style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 2)),
        actions: [
          TextButton.icon(
            onPressed: () => _open(context, const SixerAuthScreen()),
            icon: const Icon(Icons.login, color: Colors.white),
            label: const Text('Organizer Login', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Cricket for Everyone', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          const Text('View tournaments, live scores, match results and points tables without signing in.', style: TextStyle(color: Colors.grey)),
          const SizedBox(height: 24),
          DashboardCard(title: 'Tournaments', subtitle: 'Browse cricket tournaments', icon: Icons.emoji_events, color: const Color(0xFF087F5B), onTap: () => _open(context, const TournamentListScreen())),
          const SizedBox(height: 12),
          DashboardCard(title: 'Live Matches', subtitle: 'Follow matches currently in progress', icon: Icons.sports_cricket, color: Colors.red, onTap: () => _open(context, const LiveMatchesScreen(readOnly: true))),
          const SizedBox(height: 12),
          DashboardCard(title: 'Match Results', subtitle: 'See completed match scores', icon: Icons.scoreboard, color: Colors.orange, onTap: () => _open(context, const MatchResultsScreen(readOnly: true))),
          const SizedBox(height: 12),
          DashboardCard(title: 'Points Table', subtitle: 'View standings and net run rate', icon: Icons.table_chart, color: Colors.purple, onTap: () => _open(context, const PointsTableScreen())),
        ]),
      ),
    );
  }
}

class SixerHomePage extends StatefulWidget {
  const SixerHomePage({super.key});

  @override
  State<SixerHomePage> createState() => _SixerHomePageState();
}

class _SixerHomePageState extends State<SixerHomePage> {
  int selectedIndex = 0;
  late final Future<Map<String, dynamic>?> _roleFuture;
  late final Future<List<Map<String, dynamic>>> _homeMatchesFuture;
  final _homeTournamentService = SupabaseTournamentService();
  final _homeMatchService = SupabaseMatchService();
  final _homeTeamService = SupabaseTeamGroupService();

  @override
  void initState() {
    super.initState();
    _homeMatchesFuture = _loadHomeMatches();
    _roleFuture = Supabase.instance.client
        .from('user_roles')
        .select('role')
        .eq('user_id', Supabase.instance.client.auth.currentUser!.id)
        .maybeSingle();
  }

  Future<List<Map<String, dynamic>>> _loadHomeMatches() async {
    final tournaments = await _homeTournamentService.getTournaments();
    final all = <Map<String, dynamic>>[];
    for (final tournament in tournaments) {
      final tournamentId = tournament['tournamentId'].toString();
      final matches = await _homeMatchService.getMatches(tournamentId);
      final teams = await _homeTeamService.getTeams(tournamentId);
      final names = {for (final team in teams) team['teamId'].toString(): team['teamName'].toString()};
      for (final match in matches) {
        if (!['live', 'scheduled', 'completed', 'abandoned'].contains(match['status'])) continue;
        all.add({...match, 'team_a_name': names[match['team_a_id'].toString()] ?? 'Team A',
          'team_b_name': names[match['team_b_id'].toString()] ?? 'Team B',
          'tournament_name': tournament['tournamentName'].toString()});
      }
    }
    int rank(String? status) => status == 'live' ? 0 : status == 'scheduled' ? 1 : status == 'completed' ? 2 : 3;
    all.sort((a,b) {
      final byStatus = rank(a['status']?.toString()).compareTo(rank(b['status']?.toString()));
      if (byStatus != 0) return byStatus;
      return (b['created_at']?.toString() ?? '').compareTo(a['created_at']?.toString() ?? '');
    });
    final chosen = all.take(6).toList();
    for (final match in chosen) {
      final inningsPerTeam = match['innings_per_team'] as int? ?? 1;
      final scores = <String, Map<String, int>>{};
      final inningsByNumber = <int, Map<String, dynamic>>{};
      var lastInnings = 0;
      for (var n=1; n<=inningsPerTeam*2; n++) {
        final events = await _homeMatchService.getBallEvents(match['id'].toString(), n, isSuperOver:false);
        if (events.isEmpty) continue;
        lastInnings = n;
        final teamId = events.first['batting_team_id'].toString();
        final score = scores.putIfAbsent(teamId, ()=>{'runs':0,'wickets':0,'balls':0});
        final inning = <String, dynamic>{'runs':0,'wickets':0,'balls':0,'batting_team_id':teamId};
        for (final event in events) {
          final runs=(event['batter_runs'] as int? ?? 0)+(event['extra_runs'] as int? ?? 0)-(event['penalty_runs'] as int? ?? 0);
          score['runs']=score['runs']!+runs; inning['runs']=inning['runs']!+runs;
          if(event['is_wicket']==true){score['wickets']=score['wickets']!+1;inning['wickets']=inning['wickets']!+1;}
          if(event['counts_as_legal_ball']==true){score['balls']=score['balls']!+1;inning['balls']=inning['balls']!+1;}
        }
        inningsByNumber[n]=inning;
      }
      final a=scores[match['team_a_id'].toString()] ?? {'runs':0,'wickets':0,'balls':0};
      final b=scores[match['team_b_id'].toString()] ?? {'runs':0,'wickets':0,'balls':0};
      var label = match['status']=='scheduled' ? 'UPCOMING' : match['status']=='completed' ? 'COMPLETED' : match['status']=='abandoned' ? 'ABANDONED' : 'LIVE';
      var detail = match['status']=='scheduled' ? 'Scheduled match' : 'Waiting for first ball';
      final lastScore = inningsByNumber[lastInnings];
      final oversLimit=match['overs_per_innings'] as int? ?? 10;
      final inningsClosed=lastScore!=null && (lastScore['balls']! >= oversLimit*6 || lastScore['wickets']! >= (match['wickets_limit'] as int? ?? 10));
      if(match['status']=='live' && lastScore!=null && inningsClosed) {
        label='STUMPS'; detail='Innings break';
      } else if(match['status']=='live' && lastInnings==1 && lastScore!=null) {
        detail='Innings 1 • ${lastScore['balls']! ~/ 6}.${lastScore['balls']! % 6} overs';
      } else if(match['status']=='live' && lastInnings>1 && lastScore!=null) {
        final battingId=lastScore['batting_team_id'].toString();
        final opponentId=battingId==match['team_a_id'].toString()?match['team_b_id'].toString():match['team_a_id'].toString();
        final target=(scores[opponentId]?['runs'] ?? 0)+1;
        final required=target-(scores[battingId]?['runs'] ?? 0);
        detail=required>0 ? 'Target $target • Required $required runs' : 'Chase complete • scorer to finish';
      } else if(match['status']=='completed') {
        detail='Final result';
      }
      match['home_team_a_score']='${a['runs']}/${a['wickets']}';
      match['home_team_b_score']='${b['runs']}/${b['wickets']}';
      if(match['result_type']=='walkover'){
        final winnerId=match['walkover_winner_team_id']?.toString();
        match['home_team_a_score']=winnerId==match['team_a_id'].toString()?'W/O Winner':'W/O';
        match['home_team_b_score']=winnerId==match['team_b_id'].toString()?'W/O Winner':'W/O';
        detail='${winnerId==match['team_a_id'].toString()?match['team_a_name']:match['team_b_name']} won by Walkover';
      }
      match['home_status_label']=label;
      match['home_status_detail']=detail;
      match['home_last_innings']=lastInnings;
    }
    return chosen;
  }

  void openPage(String title) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => SimplePage(title: title),
      ),
    );
  }

  void openCreateTournament() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const CreateTournamentScreen(),
      ),
    );
  }

  void openTournamentList() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const TournamentListScreen(),
      ),
    );
  }

  void handleNavigation(int index) {
    setState(() {
      selectedIndex = index;
    });

    if (index == 0) return;

    if (index == 1) {
      openTournamentList();
    } else if (index == 2) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => const LiveMatchesScreen()));
    } else if (index == 3) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => const PointsTableScreen()));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF087F5B),
        foregroundColor: Colors.white,
        title: const Text(
          'SIXER',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            letterSpacing: 2,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () => openPage('Settings'),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _homeMatchesFuture,
              builder: (context, snapshot) {
                final matches = snapshot.data ?? [];
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Matches', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  if (snapshot.connectionState == ConnectionState.waiting)
                    const SizedBox(height: 110, child: Center(child: CircularProgressIndicator()))
                  else if (snapshot.hasError)
                    const Card(child: Padding(padding: EdgeInsets.all(14), child: Text('Match cards could not be loaded.')))
                  else if (matches.isEmpty)
                    const Card(child: Padding(padding: EdgeInsets.all(14), child: Text('No matches scheduled yet.')))
                  else
                    SizedBox(height: 158, child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: matches.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (context, index) {
                        final match=matches[index];
                        final teamAId=match['team_a_id'].toString();
                        final teamBId=match['team_b_id'].toString();
                        final teamAName=match['team_a_name'].toString();
                        final teamBName=match['team_b_name'].toString();
                        return SizedBox(width: 285, child: Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Expanded(child: Text(match['home_status_label'].toString(), style: TextStyle(fontWeight: FontWeight.bold, color: match['status']=='live'?Colors.red:const Color(0xFF087F5B)))),
                              Text((match['match_format'] ?? 'Other').toString(), style: const TextStyle(color: Colors.grey)),
                            ]),
                            const SizedBox(height: 4),
                            Text('$teamAName  ${match['home_team_a_score']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                            Text('$teamBName  ${match['home_team_b_score']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                            Expanded(child: Text(match['home_status_detail'].toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.grey))),
                            Align(alignment: Alignment.centerRight, child: TextButton.icon(
                              icon: const Icon(Icons.scoreboard, size: 16), label: const Text('Scorecard'),
                              onPressed: ()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>PublicMatchDetailsScreen(
                                matchId:match['id'].toString(),teamAId:teamAId,teamBId:teamBId,teamAName:teamAName,teamBName:teamBName,
                                matchFormat:(match['match_format']??'Other').toString(),matchStatus:(match['status']??'scheduled').toString(),
                                oversLimit:match['overs_per_innings'] as int? ?? 10,inningsPerTeam:match['innings_per_team'] as int? ?? 1,
                              ))),
                            )),
                          ],
                        ))));
                      },
                    )),
                  const SizedBox(height: 16),
                ]);
              },
            ),
            const Text(
              'Cricket Scoring App',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Manage tournaments and live cricket matches.',
              style: TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 12),
            FutureBuilder<Map<String, dynamic>?>(
              future: _roleFuture,
              builder: (context, snapshot) {
                final role = snapshot.data?['role'] as String?;
                final roleLabel = role == 'super_admin'
                    ? 'Super Admin'
                    : role == 'tournament_organizer'
                        ? 'Tournament Organizer'
                        : role == 'scorer'
                            ? 'Scorer'
                            : snapshot.hasError
                                ? 'Role verification failed'
                                : snapshot.connectionState == ConnectionState.waiting
                                    ? 'Checking account role...'
                                    : 'Role not assigned';
                final roleColor = role == 'super_admin'
                    ? const Color(0xFF087F5B)
                    : Colors.blueGrey;
                return Card(
                  color: roleColor.withValues(alpha: 0.10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    child: Row(
                      children: [
                        Icon(Icons.verified_user, color: roleColor),
                        const SizedBox(width: 10),
                        const Text('Your Access: ', style: TextStyle(fontWeight: FontWeight.w600)),
                        Expanded(
                          child: Text(
                            roleLabel,
                            style: TextStyle(color: roleColor, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            FutureBuilder<Map<String, dynamic>?>(
              future: _roleFuture,
              builder: (context, accessSnapshot) {
                if (accessSnapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (accessSnapshot.hasError) {
                  return const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Unable to load your permissions. Refresh and try again.'),
                    ),
                  );
                }
                final role = accessSnapshot.data?['role'] as String?;
                final canManageTournaments = role == 'super_admin' || role == 'tournament_organizer';
                final canAccessTournaments = canManageTournaments || role == 'scorer';
                final canScoreMatches = canManageTournaments || role == 'scorer';
                return Column(
                  children: [
                    if (canManageTournaments) ...[
                      DashboardCard(
                        title: 'Create Tournament',
                        subtitle: 'Create and manage your tournament',
                        icon: Icons.emoji_events,
                        color: const Color(0xFF087F5B),
                        onTap: openCreateTournament,
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (canAccessTournaments) ...[
                      DashboardCard(
                        title: 'Tournament Menu',
                        subtitle: 'Create and manage tournament teams, squads, groups and fixtures',
                        icon: Icons.emoji_events,
                        color: Colors.teal,
                        onTap: openTournamentList,
                      ),
                      const SizedBox(height: 12),
                      DashboardCard(
                        title: 'Friendly Matches Menu',
                        subtitle: 'Schedule friendly matches using tournament teams',
                        icon: Icons.sports_cricket,
                        color: Colors.indigo,
                        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FriendlyMatchesMenuScreen())),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (canScoreMatches) ...[
                      DashboardCard(
                        title: 'Live Scoring',
                        subtitle: 'Start or score an assigned cricket match',
                        icon: Icons.sports_cricket,
                        color: Colors.blue,
                        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LiveMatchesScreen())),
                      ),
                      const SizedBox(height: 12),
                    ],
                    DashboardCard(
                      title: 'Match Results',
                      subtitle: 'View completed matches',
                      icon: Icons.scoreboard,
                      color: Colors.orange,
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MatchResultsScreen(readOnly: role!='scorer' && role!='tournament_organizer' && role!='super_admin'))),
                    ),
                    const SizedBox(height: 12),
                    DashboardCard(
                      title: 'Points Table',
                      subtitle: 'View tournament standings',
                      icon: Icons.table_chart,
                      color: Colors.purple,
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PointsTableScreen())),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 24),

            const Text(
              'Sixer Cricket',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),

            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(
                      Icons.sports_cricket,
                      size: 40,
                      color: Color(0xFF087F5B),
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Your cricket scoring system starts here.',
                        style: TextStyle(fontSize: 15),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: handleNavigation,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.emoji_events),
            label: 'Tournaments',
          ),
          NavigationDestination(
            icon: Icon(Icons.sports_cricket),
            label: 'Matches',
          ),
          NavigationDestination(
            icon: Icon(Icons.table_chart),
            label: 'Points',
          ),
        ],
      ),
    );
  }
}

class DashboardCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const DashboardCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 2,
      child: ListTile(
        contentPadding: const EdgeInsets.all(16),
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.12),
          child: Icon(icon, color: color),
        ),
        title: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(subtitle),
        ),
        trailing: const Icon(
          Icons.arrow_forward_ios,
          size: 16,
        ),
        onTap: onTap,
      ),
    );
  }
}

class SimplePage extends StatelessWidget {
  final String title;

  const SimplePage({
    super.key,
    required this.title,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        backgroundColor: const Color(0xFF087F5B),
        foregroundColor: Colors.white,
      ),
      body: Center(
        child: Text(
          '$title\nComing Soon',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}
