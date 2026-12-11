import 'package:flutter/material.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import '../services/supabase_team_group_service.dart';
import 'manage_squad_screen.dart';

class ManageTeamsScreen extends StatefulWidget {
  final String tournamentId;
  final String tournamentName;
  const ManageTeamsScreen({super.key, required this.tournamentId, required this.tournamentName});
  @override
  State<ManageTeamsScreen> createState() => _ManageTeamsScreenState();
}

class _ManageTeamsScreenState extends State<ManageTeamsScreen> {
  final _service = SupabaseTeamGroupService();
  final _storage = FirebaseStorage.instance;
  final _picker = ImagePicker();
  final _name = TextEditingController();
  final _short = TextEditingController();
  XFile? _logo;
  bool _busy = false;
  late Future<List<Map<String, dynamic>>> _teams;

  @override
  void initState() {
    super.initState();
    _reload();
  }
  void _reload() => _teams = _service.getTeams(widget.tournamentId);

  Future<void> _addTeam() async {
    final name = _name.text.trim();
    final short = _short.text.trim();
    if (name.isEmpty || short.isEmpty) {
      _message('Please enter Team Name and Short Name.');
      return;
    }
    setState(() => _busy = true);
    try {
      final id = await _service.addTeam(tournamentId: widget.tournamentId, teamName: name, shortName: short);
      if (_logo != null) {
        final fileName = _logo!.name;
        final ext = fileName.contains('.') ? fileName.split('.').last.toLowerCase() : 'jpg';
        final ref = _storage.ref().child('tournaments').child(widget.tournamentId).child('teams').child(id).child('logo_${DateTime.now().millisecondsSinceEpoch}.$ext');
        await ref.putData(await _logo!.readAsBytes(), SettableMetadata(contentType: _logo!.mimeType ?? 'image/$ext'));
        await _service.updateTeamLogo(id, await ref.getDownloadURL());
      }
      _name.clear();
      _short.clear();
      _logo = null;
      if (mounted) setState(_reload);
      _message('Team added successfully.', success: true);
    } catch (e) {
      _message('Error adding team: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickLogo() async {
    try {
      final file = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 90, maxWidth: 1024, maxHeight: 1024);
      if (file != null && mounted) setState(() => _logo = file);
    } catch (e) { _message('Unable to select logo: $e'); }
  }

  Future<void> _deleteTeam(String id, String name) async {
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Delete Team'), content: Text('Delete "$name"?'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete', style: TextStyle(color: Colors.red)))],
    ));
    if (ok != true) return;
    try {
      await _service.deleteTeam(id);
      if (mounted) setState(_reload);
      _message('Team deleted.', success: true);
    } catch (e) { _message('Error deleting team: $e'); }
  }

  void _message(String text, {bool success = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), backgroundColor: success ? Colors.green : Colors.red));
  }

  @override
  void dispose() { _name.dispose(); _short.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF4F6FA),
    appBar: AppBar(title: const Text('Manage Teams'), backgroundColor: const Color(0xFF087F5B), foregroundColor: Colors.white),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.tournamentName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6), const Text('Add and manage tournament teams.'),
      ]))),
      const SizedBox(height: 16),
      const Text('Add New Team', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
        TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Team Name', hintText: 'e.g. UNI Kings', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: _short, textCapitalization: TextCapitalization.characters, maxLength: 5, decoration: const InputDecoration(labelText: 'Short Name', hintText: 'e.g. UNI', border: OutlineInputBorder())),
        const SizedBox(height: 8),
        Row(children: [
          const Icon(Icons.groups, size: 48, color: Color(0xFF087F5B)),
          const SizedBox(width: 12), Expanded(child: OutlinedButton.icon(onPressed: _busy ? null : _pickLogo, icon: const Icon(Icons.image), label: Text(_logo == null ? 'Select Team Logo' : 'Change Logo'))),
        ]),
        const SizedBox(height: 14),
        SizedBox(width: double.infinity, child: ElevatedButton.icon(onPressed: _busy ? null : _addTeam, icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.add), label: Text(_busy ? 'Saving...' : 'Add Team'), style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF087F5B), foregroundColor: Colors.white))),
      ]))),
      const SizedBox(height: 20),
      const Text('Tournament Teams', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      FutureBuilder<List<Map<String, dynamic>>>(future: _teams, builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) return Text('Unable to load teams: ${snapshot.error}');
        final teams = snapshot.data ?? [];
        if (teams.isEmpty) return const Card(child: Padding(padding: EdgeInsets.all(18), child: Center(child: Text('No teams added yet.'))));
        return Column(children: teams.map((team) {
          final id = team['teamId'].toString();
          final logo = team['logoUrl'].toString();
          return Card(child: ListTile(
            leading: logo.isNotEmpty ? Image.network(logo, width: 48, height: 48, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Icon(Icons.groups)) : const Icon(Icons.groups, size: 40, color: Color(0xFF087F5B)),
            title: Text(team['teamName'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('Short Name: ${team['shortName']}'),
            trailing: Wrap(spacing: 0, children: [
              IconButton(tooltip: 'Manage squad', icon: const Icon(Icons.groups_2, color: Color(0xFF087F5B)), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ManageSquadScreen(teamId: id, teamName: team['teamName'].toString())))),
              IconButton(tooltip: 'Delete team', icon: const Icon(Icons.delete_outline, color: Colors.red), onPressed: () => _deleteTeam(id, team['teamName'].toString())),
            ]),
          ));
        }).toList());
      }),
    ]),
  );
}
