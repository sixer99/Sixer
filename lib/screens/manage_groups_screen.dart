import 'package:flutter/material.dart';
import 'package:firebase_database/firebase_database.dart';

class ManageGroupsScreen extends StatefulWidget {
  final String tournamentId;
  final String tournamentName;

  const ManageGroupsScreen({
    super.key,
    required this.tournamentId,
    required this.tournamentName,
  });

  @override
  State<ManageGroupsScreen> createState() => _ManageGroupsScreenState();
}

class _ManageGroupsScreenState extends State<ManageGroupsScreen> {
  final DatabaseReference _root = FirebaseDatabase.instance.ref();
  final TextEditingController _groupNameController = TextEditingController();
  final Set<String> _selectedTeamIds = {};
  bool _isSaving = false;

  DatabaseReference get _groupsRef => _root
      .child('tournaments')
      .child(widget.tournamentId)
      .child('groups');

  DatabaseReference get _teamsRef => _root
      .child('tournaments')
      .child(widget.tournamentId)
      .child('teams');

  Map<String, dynamic> _asStringMap(dynamic value) {
    if (value is Map) {
      return value.map((key, val) => MapEntry(key.toString(), val));
    }
    return {};
  }

  Set<String> _teamIdsFromGroup(dynamic value) {
    final group = _asStringMap(value);
    final rawIds = group['teamIds'];
    if (rawIds is Map) {
      return rawIds.keys.map((key) => key.toString()).toSet();
    }
    if (rawIds is List) {
      return rawIds.where((id) => id != null).map((id) => id.toString()).toSet();
    }
    return {};
  }

  Future<void> _createGroup() async {
    final name = _groupNameController.text.trim();
    if (name.isEmpty) {
      _showMessage('Please enter a Group Name.');
      return;
    }
    if (_selectedTeamIds.isEmpty) {
      _showMessage('Please select at least one team for this group.');
      return;
    }

    setState(() => _isSaving = true);
    try {
      final groupRef = _groupsRef.push();
      final teamIdsMap = <String, bool>{};
      for (final teamId in _selectedTeamIds) {
        teamIdsMap[teamId] = true;
      }

      await groupRef.set({
        'groupId': groupRef.key,
        'groupName': name,
        'teamIds': teamIdsMap,
        'createdAt': ServerValue.timestamp,
      });

      _groupNameController.clear();
      _selectedTeamIds.clear();
      if (!mounted) return;
      setState(() {});
      _showMessage('Group created successfully.', isSuccess: true);
    } catch (error) {
      if (mounted) _showMessage('Error creating group: $error');
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _deleteGroup(String groupId, String groupName) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Group'),
        content: Text('Delete "$groupName"? Teams will remain in the tournament.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await _groupsRef.child(groupId).remove();
      if (mounted) _showMessage('Group deleted. Teams are available to assign again.', isSuccess: true);
    } catch (error) {
      if (mounted) _showMessage('Error deleting group: $error');
    }
  }

  void _showMessage(String message, {bool isSuccess = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isSuccess ? Colors.green : Colors.red,
      ),
    );
  }

  Widget _buildGroupsList(Map<String, dynamic> groups, Map<String, dynamic> teams) {
    if (groups.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(18),
          child: Center(child: Text('No groups created yet.')),
        ),
      );
    }

    final entries = groups.entries.toList();
    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        final group = _asStringMap(entry.value);
        final groupName = (group['groupName'] ?? 'Unnamed Group').toString();
        final memberIds = _teamIdsFromGroup(entry.value);
        final memberNames = memberIds
            .map((id) => _asStringMap(teams[id])['teamName']?.toString() ?? id)
            .toList();

        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: const Color(0xFFE0F2E9),
              child: Text(
                groupName.isNotEmpty ? groupName.substring(0, 1).toUpperCase() : 'G',
                style: const TextStyle(color: Color(0xFF087F5B), fontWeight: FontWeight.bold),
              ),
            ),
            title: Text(groupName, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(memberNames.isEmpty ? 'No teams assigned' : memberNames.join(', ')),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'View Points Table',
                  icon: const Icon(Icons.table_chart, color: Color(0xFF087F5B)),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => GroupPointsTableScreen(
                          groupName: groupName,
                          teamNames: memberNames,
                        ),
                      ),
                    );
                  },
                ),
                IconButton(
                  tooltip: 'Delete Group',
                  icon: const Icon(Icons.delete_outline, color: Colors.red),
                  onPressed: () => _deleteGroup(entry.key, groupName),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _groupNameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        title: const Text('Manage Groups', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: const Color(0xFF087F5B),
        foregroundColor: Colors.white,
      ),
      body: StreamBuilder<DatabaseEvent>(
        stream: _groupsRef.onValue,
        builder: (context, groupsSnapshot) {
          if (groupsSnapshot.hasError) {
            return Center(child: Text('Unable to load groups.\n${groupsSnapshot.error}'));
          }
          if (groupsSnapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final groups = _asStringMap(groupsSnapshot.data?.snapshot.value);
          final assignedTeamIds = <String>{};
          for (final groupValue in groups.values) {
            assignedTeamIds.addAll(_teamIdsFromGroup(groupValue));
          }

          return StreamBuilder<DatabaseEvent>(
            stream: _teamsRef.onValue,
            builder: (context, teamsSnapshot) {
              if (teamsSnapshot.hasError) {
                return Center(child: Text('Unable to load tournament teams.\n${teamsSnapshot.error}'));
              }
              if (teamsSnapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              final teams = _asStringMap(teamsSnapshot.data?.snapshot.value);
              final teamEntries = teams.entries.toList();

              return SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.account_tree, size: 40, color: Color(0xFF087F5B)),
                            const SizedBox(height: 8),
                            Text(widget.tournamentName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 4),
                            const Text('Create groups and assign tournament teams. Each team can belong to one group.', style: TextStyle(color: Colors.grey)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    const Text('Create New Group', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TextField(
                              controller: _groupNameController,
                              textCapitalization: TextCapitalization.words,
                              decoration: const InputDecoration(
                                labelText: 'Group Name',
                                hintText: 'e.g. Group A',
                                prefixIcon: Icon(Icons.group_work),
                                border: OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 16),
                            const Text('Select Teams', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                            const SizedBox(height: 6),
                            if (teamEntries.isEmpty)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 12),
                                child: Text('No tournament teams found. Add teams first in Manage Teams.'),
                              )
                            else
                              ...teamEntries.map((entry) {
                                final team = _asStringMap(entry.value);
                                final teamName = (team['teamName'] ?? 'Unnamed Team').toString();
                                final shortName = (team['shortName'] ?? '').toString();
                                final isAssigned = assignedTeamIds.contains(entry.key);
                                final isSelected = _selectedTeamIds.contains(entry.key);
                                return CheckboxListTile(
                                  value: isSelected,
                                  dense: true,
                                  controlAffinity: ListTileControlAffinity.leading,
                                  title: Text(teamName),
                                  subtitle: Text(isAssigned ? 'Already assigned to a group' : 'Short Name: $shortName'),
                                  secondary: CircleAvatar(
                                    backgroundColor: const Color(0xFFE0F2E9),
                                    child: Text(shortName.isEmpty ? 'T' : shortName, style: const TextStyle(color: Color(0xFF087F5B), fontSize: 12)),
                                  ),
                                  onChanged: isAssigned || _isSaving
                                      ? null
                                      : (checked) {
                                          setState(() {
                                            if (checked == true) {
                                              _selectedTeamIds.add(entry.key);
                                            } else {
                                              _selectedTeamIds.remove(entry.key);
                                            }
                                          });
                                        },
                                );
                              }),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                onPressed: _isSaving || teamEntries.isEmpty ? null : _createGroup,
                                icon: _isSaving
                                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                    : const Icon(Icons.add),
                                label: Text(_isSaving ? 'Saving...' : 'Create Group'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF087F5B),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    const Text('Tournament Groups', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    _buildGroupsList(groups, teams),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}


class GroupPointsTableScreen extends StatelessWidget {
  final String groupName;
  final List<String> teamNames;

  const GroupPointsTableScreen({
    super.key,
    required this.groupName,
    required this.teamNames,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        title: Text('$groupName Points Table'),
        backgroundColor: const Color(0xFF087F5B),
        foregroundColor: Colors.white,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              groupName,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            const Text(
              'Points and NRR will update automatically from Round Match results. Values currently start at zero.',
              style: TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: Card(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SingleChildScrollView(
                    child: DataTable(
                      headingRowColor: WidgetStateProperty.all(
                        const Color(0xFFE0F2E9),
                      ),
                      columns: const [
                        DataColumn(label: Text('Team Name')),
                        DataColumn(label: Text('Points')),
                        DataColumn(label: Text('NRR')),
                        DataColumn(label: Text('Matches')),
                        DataColumn(label: Text('Win')),
                        DataColumn(label: Text('Loss')),
                        DataColumn(label: Text('Draw')),
                        DataColumn(label: Text('Tie')),
                      ],
                      rows: teamNames.map((teamName) {
                        return DataRow(
                          cells: [
                            DataCell(Text(teamName)),
                            const DataCell(Text('0')),
                            const DataCell(Text('0.00')),
                            const DataCell(Text('0')),
                            const DataCell(Text('0')),
                            const DataCell(Text('0')),
                            const DataCell(Text('0')),
                            const DataCell(Text('0')),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
