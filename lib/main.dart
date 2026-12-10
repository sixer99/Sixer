
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'supabase_config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'screens/sixer_auth_screen.dart';
import 'screens/sixer_auth_gate.dart';

import 'firebase_options.dart';
import 'screens/create_tournament_screen.dart';
import 'screens/tournament_list_screen.dart';
import 'screens/match_results_screen.dart';
import 'screens/live_matches_screen.dart';
import 'screens/points_table_screen.dart';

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
          DashboardCard(title: 'Live Matches', subtitle: 'Follow matches currently in progress', icon: Icons.sports_cricket, color: Colors.red, onTap: () => _open(context, const LiveMatchesScreen())),
          const SizedBox(height: 12),
          DashboardCard(title: 'Match Results', subtitle: 'See completed match scores', icon: Icons.scoreboard, color: Colors.orange, onTap: () => _open(context, const MatchResultsScreen())),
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
              future: Supabase.instance.client
                  .from('user_roles')
                  .select('role')
                  .eq('user_id', Supabase.instance.client.auth.currentUser!.id)
                  .maybeSingle(),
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
              future: Supabase.instance.client
                  .from('user_roles')
                  .select('role')
                  .eq('user_id', Supabase.instance.client.auth.currentUser!.id)
                  .maybeSingle(),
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
                final canManageTournaments =
                    role == 'super_admin' || role == 'tournament_organizer';
                final canScoreMatches =
                    canManageTournaments || role == 'scorer';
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
                      DashboardCard(
                        title: 'My Tournaments',
                        subtitle: 'View your saved tournaments',
                        icon: Icons.list_alt,
                        color: Colors.teal,
                        onTap: openTournamentList,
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
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MatchResultsScreen())),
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
