import 'package:flutter/material.dart';
import '../services/supabase_team_group_service.dart';

class ManageGroupsScreen extends StatefulWidget {
  final String tournamentId;
  final String tournamentName;
  const ManageGroupsScreen({super.key, required this.tournamentId, required this.tournamentName});
  @override
  State<ManageGroupsScreen> createState() => _ManageGroupsScreenState();
}

class _ManageGroupsScreenState extends State<ManageGroupsScreen> {
  final _service = SupabaseTeamGroupService();
  final _groupName = TextEditingController();
  final Set<String> _selectedTeamIds = {};
  bool _busy = false;
  late Future<List<Map<String, dynamic>>> _groups;
  late Future<List<Map<String, dynamic>>> _teams;

  @override
  void initState() { super.initState(); _reload(); }
  void _reload() {
    _groups = _service.getGroups(widget.tournamentId);
    _teams = _service.getTeams(widget.tournamentId);
  }
  void _message(String message, {bool success = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), backgroundColor: success ? Colors.green : Colors.red));
  }

  Future<void> _createGroup() async {
    final name = _groupName.text.trim();
    if (name.isEmpty) { _message('Please enter a Group Name.'); return; }
    if (_selectedTeamIds.isEmpty) { _message('Please select at least one team.'); return; }
    setState(() => _busy = true);
    try {
      await _service.createGroup(tournamentId: widget.tournamentId, groupName: name, teamIds: _selectedTeamIds.toList());
      _groupName.clear(); _selectedTeamIds.clear();
      if (mounted) setState(_reload);
      _message('Group created successfully.', success: true);
    } catch (e) { _message('Error creating group: $e'); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _deleteGroup(String id, String name) async {
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Delete Group'), content: Text('Delete "$name"? Teams will remain in tournament.'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete', style: TextStyle(color: Colors.red)))],
    ));
    if (ok != true) return;
    try {
      await _service.deleteGroup(id);
      if (mounted) setState(_reload);
      _message('Group deleted successfully.', success: true);
    } catch (e) { _message('Error deleting group: $e'); }
  }


  Future<void> _editGroup(Map<String, dynamic> group, List<Map<String, dynamic>> teams, List<Map<String, dynamic>> groups) async {
    final groupId = group['groupId'].toString();
    final nameController = TextEditingController(text: group['groupName'].toString());
    final selected = (group['teamIds'] as List? ?? []).map((v) => v.toString()).toSet();
    final assignedElsewhere = <String>{};
    for (final other in groups) {
      if (other['groupId'].toString() != groupId) {
        assignedElsewhere.addAll((other['teamIds'] as List? ?? []).map((v) => v.toString()));
      }
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, dialogSetState) => AlertDialog(
          title: const Text('Edit Group'),
          content: SizedBox(width: double.maxFinite, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: nameController, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Group Name', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            const Align(alignment: Alignment.centerLeft, child: Text('Select Teams', style: TextStyle(fontWeight: FontWeight.bold))),
            ...teams.map((team) {
              final teamId = team['teamId'].toString();
              final locked = assignedElsewhere.contains(teamId);
              final short = team['shortName'].toString();
              return CheckboxListTile(
                value: selected.contains(teamId), dense: true, controlAffinity: ListTileControlAffinity.leading,
                title: Text(team['teamName'].toString()),
                subtitle: Text(locked ? 'Assigned to another group' : 'Short Name: $short'),
                onChanged: locked ? null : (checked) => dialogSetState(() { if (checked == true) { selected.add(teamId); } else { selected.remove(teamId); } }),
              );
            }),
          ]))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () {
              if (nameController.text.trim().isEmpty || selected.isEmpty) return;
              Navigator.pop(ctx, true);
            }, child: const Text('Save Changes')),
          ],
        ),
      ),
    );
    if (saved == true) {
      try {
        await _service.updateGroup(groupId: groupId, groupName: nameController.text.trim(), teamIds: selected.toList());
        if (mounted) setState(_reload);
        _message('Group updated successfully.', success: true);
      } catch (e) { _message('Error updating group: $e'); }
    }
    nameController.dispose();
  }

  @override
  void dispose() { _groupName.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF4F6FA),
    appBar: AppBar(title: const Text('Manage Groups'), backgroundColor: const Color(0xFF087F5B), foregroundColor: Colors.white),
    body: FutureBuilder<List<Map<String, dynamic>>>(future: _teams, builder: (context, teamSnapshot) {
      if (teamSnapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
      if (teamSnapshot.hasError) return Center(child: Text('Unable to load teams: ${teamSnapshot.error}'));
      final teams = teamSnapshot.data ?? [];
      final assigned = <String>{};
      return FutureBuilder<List<Map<String, dynamic>>>(future: _groups, builder: (context, groupSnapshot) {
        if (groupSnapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
        if (groupSnapshot.hasError) return Center(child: Text('Unable to load groups: ${groupSnapshot.error}'));
        final groups = groupSnapshot.data ?? [];
        for (final group in groups) { assigned.addAll((group['teamIds'] as List? ?? []).map((id) => id.toString())); }
        return ListView(padding: const EdgeInsets.all(16), children: [
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.account_tree, size: 40, color: Color(0xFF087F5B)), const SizedBox(height: 8),
            Text(widget.tournamentName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)), const SizedBox(height: 4),
            const Text('Create groups and assign tournament teams. Each team can belong to one group.'),
          ]))),
          const SizedBox(height: 16), const Text('Create New Group', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)), const SizedBox(height: 10),
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(controller: _groupName, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Group Name', hintText: 'e.g. Group A', border: OutlineInputBorder())),
            const SizedBox(height: 12), const Text('Select Teams', style: TextStyle(fontWeight: FontWeight.bold)),
            if (teams.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('No teams found. Add teams first.')),
            ...teams.map((team) {
              final id = team['teamId'].toString(); final name = team['teamName'].toString(); final short = team['shortName'].toString();
              final isAssigned = assigned.contains(id);
              return CheckboxListTile(value: _selectedTeamIds.contains(id), dense: true, controlAffinity: ListTileControlAffinity.leading,
                title: Text(name), subtitle: Text(isAssigned ? 'Already assigned to a group' : 'Short Name: $short'),
                secondary: CircleAvatar(backgroundColor: const Color(0xFFE0F2E9), child: Text(short.isEmpty ? 'T' : short, style: const TextStyle(color: Color(0xFF087F5B), fontSize: 12))),
                onChanged: isAssigned || _busy ? null : (checked) => setState(() { if (checked == true) { _selectedTeamIds.add(id); } else { _selectedTeamIds.remove(id); } }),
              );
            }),
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, child: ElevatedButton.icon(onPressed: _busy || teams.isEmpty ? null : _createGroup, icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.add), label: Text(_busy ? 'Saving...' : 'Create Group'), style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF087F5B), foregroundColor: Colors.white))),
          ]))),
          const SizedBox(height: 20), const Text('Tournament Groups', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)), const SizedBox(height: 10),
          if (groups.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(18), child: Center(child: Text('No groups created yet.')))),
          ...groups.map((group) {
            final id = group['groupId'].toString(); final name = group['groupName'].toString();
            final memberIds = (group['teamIds'] as List? ?? []).map((v) => v.toString()).toList();
            final memberNames = memberIds.map((memberId) => teams.firstWhere((t) => t['teamId'].toString() == memberId, orElse: () => {'teamName': memberId})['teamName'].toString()).toList();
            return Card(margin: const EdgeInsets.only(bottom: 10), child: ListTile(
              leading: CircleAvatar(backgroundColor: const Color(0xFFE0F2E9), child: Text(name.isEmpty ? 'G' : name.substring(0,1).toUpperCase(), style: const TextStyle(color: Color(0xFF087F5B)))),
              title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold)), subtitle: Text(memberNames.isEmpty ? 'No teams assigned' : memberNames.join(', ')),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(tooltip: 'Edit Group', icon: const Icon(Icons.edit_outlined, color: Color(0xFF087F5B)), onPressed: _busy ? null : () => _editGroup(group, teams, groups)),
                IconButton(tooltip: 'Delete Group', icon: const Icon(Icons.delete_outline, color: Colors.red), onPressed: () => _deleteGroup(id, name)),
              ]),
            ));
          }),
        ]);
      });
    }),
  );
}
