import 'dart:async';
import 'package:flutter/material.dart';
import '../services/supabase_player_service.dart';

class ManageSquadScreen extends StatefulWidget {
  final String teamId;
  final String teamName;
  const ManageSquadScreen({super.key, required this.teamId, required this.teamName});
  @override
  State<ManageSquadScreen> createState() => _ManageSquadScreenState();
}

class _ManageSquadScreenState extends State<ManageSquadScreen> {
  final _service = SupabasePlayerService();
  final _search = TextEditingController();
  List<Map<String, dynamic>> _directory = [];
  List<Map<String, dynamic>> _squad = [];
  List<Map<String, dynamic>> _recentPlayers = [];
  Timer? _searchDebounce;
  bool _searching = false;
  String? _selectedPlayer;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([_service.getPlayers(query:_search.text,limit:50), _service.getTeamSquad(widget.teamId), _service.getRecentlyUsedPlayersForTeam(widget.teamId,limit:10)]);
      if (!mounted) return;
      setState(() {
        _directory = results[0]; _squad = results[1]; _recentPlayers=results[2]; _searching=false;
        final ids = _squad.map((p) => p['id'].toString()).toSet();
        final available = _directory.where((p) => !ids.contains(p['id'].toString())).toList();
        _selectedPlayer = available.isEmpty ? null : available.first['id'].toString();
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() => _loading = false);
      _message('Unable to load squad: $e');
    }
  }

  List<Map<String,dynamic>> get _recentAvailable {
    final ids=_squad.map((p)=>p['id'].toString()).toSet();
    return _recentPlayers.where((p)=>!ids.contains(p['id'].toString())).toList();
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    setState(()=>_searching=true);
    _searchDebounce=Timer(const Duration(milliseconds:300),() async {
      try{
        final rows=await _service.getPlayers(query:value,limit:50);
        if(!mounted)return;
        final ids=_squad.map((p)=>p['id'].toString()).toSet();
        final available=rows.where((p)=>!ids.contains(p['id'].toString())).toList();
        setState(() {_directory=rows;_selectedPlayer=available.isEmpty?null:available.first['id'].toString();_searching=false;});
      }catch(e){if(mounted){setState(()=>_searching=false);_message('Player search failed: $e');}}
    });
  }

  Future<void> _assignRecent(Map<String,dynamic> player) async {
    if(_busy)return;
    setState(()=>_busy=true);
    try{await _service.assignPlayer(widget.teamId,player['id'].toString());await _load();_message('Recently used player assigned.',success:true);}
    catch(e){_message('Could not assign player: $e');}
    finally{if(mounted)setState(()=>_busy=false);}
  }

  List<Map<String, dynamic>> get _available {
    final ids = _squad.map((p) => p['id'].toString()).toSet();
    final query = _search.text.trim().toLowerCase();
    return _directory.where((p) => !ids.contains(p['id'].toString()) && p['player_name'].toString().toLowerCase().contains(query)).toList();
  }

  void _message(String message, {bool success = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), backgroundColor: success ? Colors.green : Colors.red));
  }

  Future<void> _assign() async {
    if (_selectedPlayer == null || _busy) return;
    setState(() => _busy = true);
    try { await _service.assignPlayer(widget.teamId, _selectedPlayer!); await _load(); _message('Player assigned to squad.', success: true); }
    catch (e) { _message('Could not assign player: $e'); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _remove(Map<String, dynamic> player) async {
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Remove player from squad?'),
      content: Text('Remove ${player['player_name']} from ${widget.teamName}? The shared player profile will remain.'),
      actions: [TextButton(onPressed: ()=>Navigator.pop(ctx,false), child: const Text('Cancel')), TextButton(onPressed: ()=>Navigator.pop(ctx,true), child: const Text('Remove'))],
    ));
    if (confirmed != true) return;
    try { await _service.removePlayerFromSquad(widget.teamId, player['id'].toString()); await _load(); _message('Player removed from squad.', success: true); }
    catch (e) { _message('Could not remove player: $e'); }
  }

  Future<void> _addPlayer() async {
    final name = TextEditingController();
    final mobile = TextEditingController();
    String? batting, bowling, role;
    final created = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setDialogState) => AlertDialog(
      title: const Text('Add player to directory'),
      content: SingleChildScrollView(child: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Player Name *')),
        TextField(controller: mobile, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Mobile Number (optional)')),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(value: batting, decoration: const InputDecoration(labelText: 'Batting Style (optional)'), items: const ['Left Hand','Right Hand'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(), onChanged:(v)=>setDialogState(()=>batting=v)),
        DropdownButtonFormField<String>(value: bowling, decoration: const InputDecoration(labelText: 'Bowling Style (optional)'), items: const ['Left Arm Fast','Left Arm Medium','Left Arm Spin','Right Arm Fast','Right Arm Medium','Right Arm Spin'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(), onChanged:(v)=>setDialogState(()=>bowling=v)),
        DropdownButtonFormField<String>(value: role, decoration: const InputDecoration(labelText: 'Player Role (optional)'), items: const ['Batsman','Bowler','All-rounder','Wicket Keeper'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(), onChanged:(v)=>setDialogState(()=>role=v)),
      ]))),
      actions: [TextButton(onPressed: ()=>Navigator.pop(ctx,false), child: const Text('Cancel')), FilledButton(onPressed: ()=>Navigator.pop(ctx,name.text.trim().isNotEmpty), child: const Text('Create'))],
    )));
    if (created != true || name.text.trim().isEmpty || !mounted) { name.dispose(); mobile.dispose(); return; }
    setState(() => _busy = true);
    try {
      final id = await _service.createPlayer(playerName: name.text, mobileNumber: mobile.text, battingStyle: batting, bowlingStyle: bowling, playerRole: role);
      await _service.assignPlayer(widget.teamId, id); await _load(); _message('Player created and added to squad.', success: true);
    } catch (e) { _message('Could not create player: $e'); }
    finally { name.dispose(); mobile.dispose(); if (mounted) setState(() => _busy = false); }
  }

  @override
  void dispose() { _searchDebounce?.cancel(); _search.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('${widget.teamName} Squad'), backgroundColor: const Color(0xFF087F5B), foregroundColor: Colors.white),
    backgroundColor: const Color(0xFFF4F6FA),
    body: _loading ? const Center(child: CircularProgressIndicator()) : ListView(padding: const EdgeInsets.all(16), children: [
      Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Assign existing player', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if(_recentAvailable.isNotEmpty)...[
          const Text('Recently Used Players',style:TextStyle(fontWeight:FontWeight.bold)),
          const SizedBox(height:4),
          for(final player in _recentAvailable)ListTile(
            dense:true,
            leading:const CircleAvatar(child:Icon(Icons.history)),
            title:Text(player['player_name'].toString()),
            subtitle:Text([player['player_role'],player['batting_style'],player['bowling_style']].where((v)=>v!=null&&v.toString().isNotEmpty).join(' • ')),
            trailing:IconButton(tooltip:'Add to squad',icon:const Icon(Icons.person_add_alt_1,color:Color(0xFF087F5B)),onPressed:_busy?null:()=>_assignRecent(player)),
          ),
          const Divider(),
        ],
        TextField(controller: _search, decoration: const InputDecoration(labelText: 'All Players — Search directory (up to 50 results)', prefixIcon: Icon(Icons.search), border: OutlineInputBorder()), onChanged: _onSearchChanged),
        if(_searching)const Padding(padding:EdgeInsets.symmetric(vertical:8),child:LinearProgressIndicator()),

        const SizedBox(height: 8),
        if (_available.isEmpty) const Text('No unassigned players match. Add a new player or clear the search.')
        else DropdownButtonFormField<String>(value: _available.any((p)=>p['id'].toString()==_selectedPlayer) ? _selectedPlayer : _available.first['id'].toString(), decoration: const InputDecoration(labelText: 'Player'), items: _available.map((p)=>DropdownMenuItem(value:p['id'].toString(),child:Text(p['player_name'].toString()))).toList(), onChanged:(v)=>setState(()=>_selectedPlayer=v)),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: FilledButton.icon(onPressed: _busy || _available.isEmpty ? null : _assign, icon: const Icon(Icons.person_add_alt_1), label: const Text('Assign Player'))),
          const SizedBox(width: 8),
          Expanded(child: OutlinedButton.icon(onPressed: _busy ? null : _addPlayer, icon: const Icon(Icons.add), label: const Text('Add New Player'))),
        ]),
      ]))),
      const SizedBox(height: 12),
      Text('Selected Players (${_squad.length})', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      if (_squad.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(18), child: Text('No players in this squad yet. Add players to enable mandatory batsman selection during live scoring.'))),
      for (final player in _squad) Card(child: ListTile(
        leading: const CircleAvatar(child: Icon(Icons.person)),
        title: Text(player['player_name'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text([player['player_role'], player['batting_style'], player['bowling_style']].where((v)=>v!=null && v.toString().isNotEmpty).join(' • ')),
        trailing: IconButton(tooltip: 'Remove from squad', icon: const Icon(Icons.person_remove_alt_1, color: Colors.red), onPressed: _busy ? null : ()=>_remove(player)),
      )),
    ]),
  );
}
