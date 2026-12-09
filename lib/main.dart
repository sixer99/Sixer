import 'package:flutter/material.dart';

void main() {
  runApp(const SixerApp());
}

class SixerApp extends StatelessWidget {
  const SixerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Sixer Cricket',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF087F5B)),
        useMaterial3: true,
      ),
      home: const SixerDashboard(),
    );
  }
}

class SixerDashboard extends StatelessWidget {
  const SixerDashboard({super.key});

  static const dashboardItems = <_DashboardItem>[
    _DashboardItem('Create Tournament', Icons.emoji_events_outlined),
    _DashboardItem('My Tournaments', Icons.list_alt),
    _DashboardItem('Live Scoring', Icons.scoreboard_outlined),
    _DashboardItem('Match Results', Icons.history),
    _DashboardItem('Points Table', Icons.table_chart_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sixer Cricket'),
        centerTitle: true,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Dashboard', style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 8),
                Text('Your cricket tournaments and matches',
                    style: Theme.of(context).textTheme.bodyLarge),
                const SizedBox(height: 24),
                Expanded(
                  child: GridView.builder(
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 260,
                      mainAxisExtent: 150,
                      crossAxisSpacing: 16,
                      mainAxisSpacing: 16,
                    ),
                    itemCount: dashboardItems.length,
                    itemBuilder: (context, index) {
                      final item = dashboardItems[index];
                      return Card(
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('${item.title} will be added in the next development step.')),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(item.icon, size: 36, color: Theme.of(context).colorScheme.primary),
                                const SizedBox(height: 12),
                                Text(item.title, textAlign: TextAlign.center,
                                    style: Theme.of(context).textTheme.titleMedium),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DashboardItem {
  const _DashboardItem(this.title, this.icon);
  final String title;
  final IconData icon;
}
