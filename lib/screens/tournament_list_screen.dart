import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/supabase_tournament_service.dart';
import 'manage_teams_screen.dart';
import 'manage_groups_screen.dart';
import 'create_match_screen.dart';
import 'reports_screen.dart';

class TournamentListScreen extends StatefulWidget {
  const TournamentListScreen({super.key});

  @override
  State<TournamentListScreen> createState() => _TournamentListScreenState();
}

class _TournamentListScreenState extends State<TournamentListScreen> {
  final SupabaseTournamentService _tournamentService = SupabaseTournamentService();
  late Future<List<Map<String, dynamic>>> _tournamentsFuture;
  late Future<String?> _roleFuture;

  @override
  void initState() {
    super.initState();
    _roleFuture = _fetchRole();
    _loadTournaments();
  }

  void _loadTournaments() {
    _tournamentsFuture = _fetchTournaments();
  }

  Future<String?> _fetchRole() async {
    final user=Supabase.instance.client.auth.currentUser;
    if(user==null)return null;
    final row=await Supabase.instance.client.from('user_roles').select('role').eq('user_id',user.id).maybeSingle();
    return row?['role'] as String?;
  }

  Future<List<Map<String, dynamic>>> _fetchTournaments() async {
    return await _tournamentService.getTournaments();
  }

  Future<void> _refreshTournaments() async {
    setState(_loadTournaments);
    await _tournamentsFuture;
  }

  Future<void> _deleteTournament(String tournamentId, String tournamentName) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Tournament'),
        content: Text('Are you sure you want to delete "$tournamentName"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await _tournamentService.deleteTournament(tournamentId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tournament deleted successfully'), backgroundColor: Colors.green),
      );
      setState(_loadTournaments);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error deleting tournament: $error'), backgroundColor: Colors.red),
      );
    }
  }

  String _formatDate(String dateValue) {
    final date = DateTime.tryParse(dateValue);
    if (date == null) return 'Date not available';
    return '${date.day}/${date.month}/${date.year}';
  }

  void _openTournament(Map<String, dynamic> tournament) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => TournamentDetailsScreen(tournament: tournament)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        title: const Text('Tournaments', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: const Color(0xFF087F5B),
        foregroundColor: Colors.white,
        actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: _refreshTournaments)],
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _tournamentsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text('Unable to load tournaments.\n${snapshot.error}', textAlign: TextAlign.center),
              ),
            );
          }

          final tournaments = snapshot.data ?? [];
          if (tournaments.isEmpty) {
            return const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.emoji_events_outlined, size: 70, color: Colors.grey),
                  SizedBox(height: 12),
                  Text('No tournaments found', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  SizedBox(height: 6),
                  Text('No tournaments available yet.'),
                ],
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: _refreshTournaments,
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: tournaments.length,
              itemBuilder: (context, index) {
                final tournament = tournaments[index];
                final id = tournament['tournamentId'].toString();
                final name = tournament['tournamentName'].toString();
                final year = tournament['tournamentYear'].toString();
                final date = _formatDate(tournament['startDate'].toString());

                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  elevation: 2,
                  child: ListTile(
                    contentPadding: const EdgeInsets.all(16),
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFE0F2E9),
                      child: Icon(Icons.emoji_events, color: Color(0xFF087F5B)),
                    ),
                    title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('Year: $year\nStart Date: $date'),
                    ),
                    trailing: FutureBuilder<String?>(
                      future: _roleFuture,
                      builder: (context, roleSnapshot) {
                        final role=roleSnapshot.data;
                        final canDelete=role=='super_admin'||role=='tournament_organizer';
                        if(Supabase.instance.client.auth.currentUser==null || roleSnapshot.connectionState==ConnectionState.waiting) {
                          return const Icon(Icons.arrow_forward_ios,size:16);
                        }
                        return PopupMenuButton<String>(
                          onSelected:(value){
                            if(value=='open')_openTournament(tournament);
                            else if(value=='delete' && canDelete)_deleteTournament(id,name);
                          },
                          itemBuilder:(context)=>[
                            const PopupMenuItem(value:'open',child:Row(children:[Icon(Icons.open_in_new),SizedBox(width:8),Text('Open')])),
                            if(canDelete)const PopupMenuItem(value:'delete',child:Row(children:[Icon(Icons.delete,color:Colors.red),SizedBox(width:8),Text('Delete')])),
                          ],
                        );
                      },
                    ),
                    onTap: () => _openTournament(tournament),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class TournamentDetailsScreen extends StatefulWidget {
  final Map<String, dynamic> tournament;
  const TournamentDetailsScreen({super.key, required this.tournament});
  @override
  State<TournamentDetailsScreen> createState() => _TournamentDetailsScreenState();
}

class _TournamentDetailsScreenState extends State<TournamentDetailsScreen> {
  late Future<String?> _roleFuture;

  @override
  void initState() {
    super.initState();
    _roleFuture = _fetchRole();
  }

  Future<String?> _fetchRole() async {
    final user=Supabase.instance.client.auth.currentUser;
    if(user==null)return null;
    final row=await Supabase.instance.client.from('user_roles').select('role').eq('user_id',user.id).maybeSingle();
    return row?['role'] as String?;
  }

  String _formatDate(String dateValue) {
    final date=DateTime.tryParse(dateValue);
    if(date==null)return 'Not available';
    return '${date.day}/${date.month}/${date.year}';
  }

  void _openManageTeams(BuildContext context) {
    Navigator.push(context,MaterialPageRoute(builder:(context)=>ManageTeamsScreen(
      tournamentId:widget.tournament['tournamentId'].toString(),
      tournamentName:widget.tournament['tournamentName'].toString(),
    )));
  }

  void _openCreateMatch(BuildContext context) {
    Navigator.push(context,MaterialPageRoute(builder:(context)=>CreateMatchScreen(
      tournamentId:widget.tournament['tournamentId'].toString(),
      tournamentName:widget.tournament['tournamentName'].toString(),
    )));
  }

  void _openManageGroups(BuildContext context) {
    Navigator.push(context,MaterialPageRoute(builder:(context)=>ManageGroupsScreen(
      tournamentId:widget.tournament['tournamentId'].toString(),
      tournamentName:widget.tournament['tournamentName'].toString(),
    )));
  }

  void _openReports(BuildContext context) {
    Navigator.push(context,MaterialPageRoute(builder:(context)=>ReportsScreen(
      tournamentId:widget.tournament['tournamentId'].toString(),
      tournamentName:widget.tournament['tournamentName'].toString(),
    )));
  }

  Widget _actionButton({required String label,required IconData icon,required VoidCallback onPressed,Color color=const Color(0xFF087F5B)}) {
    return SizedBox(width:double.infinity,child:ElevatedButton.icon(
      onPressed:onPressed,icon:Icon(icon),label:Text(label),
      style:ElevatedButton.styleFrom(backgroundColor:color,foregroundColor:Colors.white,padding:const EdgeInsets.symmetric(vertical:16),textStyle:const TextStyle(fontSize:16,fontWeight:FontWeight.bold)),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final t=widget.tournament;
    return Scaffold(
      backgroundColor:const Color(0xFFF4F6FA),
      appBar:AppBar(title:const Text('Tournament Details'),backgroundColor:const Color(0xFF087F5B),foregroundColor:Colors.white),
      body:SingleChildScrollView(padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Icon(Icons.emoji_events,size:65,color:Color(0xFF087F5B)),
        const SizedBox(height:20),
        Text(t['tournamentName'].toString(),style:const TextStyle(fontSize:24,fontWeight:FontWeight.bold)),
        const SizedBox(height:20),
        Text('Tournament Year: ${t['tournamentYear']}',style:const TextStyle(fontSize:17)),
        const SizedBox(height:12),
        Text('Start Date: ${_formatDate(t['startDate'].toString())}',style:const TextStyle(fontSize:17)),
        const SizedBox(height:12),
        Text('Status: ${t['status']}',style:const TextStyle(fontSize:17)),
        const SizedBox(height:24),
        FutureBuilder<String?>(future:_roleFuture,builder:(context,snapshot){
          if(snapshot.connectionState==ConnectionState.waiting)return const Center(child:CircularProgressIndicator());
          if(snapshot.hasError)return const Text('Unable to verify permissions. Try refreshing.');
          final role=snapshot.data;
          final canManage=role=='super_admin'||role=='tournament_organizer';
          final canScore=role=='super_admin'||role=='scorer';
          return Column(children:[
            if(canScore)...[
              _actionButton(label:'Create Match',icon:Icons.sports_cricket,onPressed:()=>_openCreateMatch(context)),
              const SizedBox(height:12),
            ],
            if(canManage)...[
              _actionButton(label:'Manage Teams & Squads',icon:Icons.groups,onPressed:()=>_openManageTeams(context)),
              const SizedBox(height:12),
              _actionButton(label:'Manage Groups',icon:Icons.account_tree,onPressed:()=>_openManageGroups(context),color:const Color(0xFF3859A6)),
              const SizedBox(height:12),
            ],
            _actionButton(label:'Reports & Downloads',icon:Icons.analytics,onPressed:()=>_openReports(context),color:const Color(0xFF3859A6)),
            if(!canScore && Supabase.instance.client.auth.currentUser!=null)...[
              const SizedBox(height:12),
              const Text('Your account is view-only. Contact a Sixer administrator to request an Organizer or Scorer role.',style:TextStyle(color:Colors.grey)),
            ],
            if(Supabase.instance.client.auth.currentUser==null)...[
              const SizedBox(height:12),
              const Text('Public viewing is available without login.',style:TextStyle(color:Colors.grey)),
            ],
          ]);
        }),
      ])),
    );
  }
}
