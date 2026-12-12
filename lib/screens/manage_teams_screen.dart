import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/supabase_team_group_service.dart';

class ManageTeamsScreen extends StatefulWidget {
  final String tournamentId;
  final String tournamentName;

  const ManageTeamsScreen({
    super.key,
    required this.tournamentId,
    required this.tournamentName,
  });

  @override
  State<ManageTeamsScreen> createState() => _ManageTeamsScreenState();
}

class _ManageTeamsScreenState extends State<ManageTeamsScreen> {
  final _service = SupabaseTeamGroupService();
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

  Future<String> _uploadLogo(XFile file, String teamId) async {
    final bytes = await file.readAsBytes();
    final fileName = file.name;
    final ext = fileName.contains('.') ? fileName.split('.').last.toLowerCase() : 'jpg';
    final path = '${widget.tournamentId}/${teamId}/logo_${DateTime.now().millisecondsSinceEpoch}.$ext';
    await Supabase.instance.client.storage.from('team-logos').uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(
        contentType: file.mimeType ?? 'image/$ext',
        cacheControl: '3600',
        upsert: false,
      ),
    );
    return Supabase.instance.client.storage.from('team-logos').getPublicUrl(path);
  }

  Future<void> _addTeam() async {
    final name = _name.text.trim();
    final short = _short.text.trim();
    if (name.isEmpty || short.isEmpty) {
      _message('Please enter Team Name and Short Name.');
      return;
    }
    setState(() => _busy = true);
    try {
      final id = await _service.addTeam(
        tournamentId: widget.tournamentId,
        teamName: name,
        shortName: short,
      );
      if (_logo != null) {
        final url = await _uploadLogo(_logo!, id);
        await _service.updateTeamLogo(id, url);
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

  Future<XFile?> _chooseLogo() async {
    try {
      return await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 90,
        maxWidth: 1024,
        maxHeight: 1024,
      );
    } catch (e) {
      _message('Unable to select logo: $e');
      return null;
    }
  }

  Future<void> _pickLogo() async {
    final file = await _chooseLogo();
    if (file != null && mounted) setState(() => _logo = file);
  }

  Widget _selectedLogoPreview(XFile? file, {double size = 48}) {
    if (file == null) {
      return Icon(Icons.groups, size: size, color: const Color(0xFF087F5B));
    }
    return FutureBuilder<Uint8List>(
      future: file.readAsBytes(),
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return Image.memory(snapshot.data!, width: size, height: size, fit: BoxFit.contain);
        }
        return SizedBox(
          width: size,
          height: size,
          child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        );
      },
    );
  }

  Future<void> _editTeam(Map<String, dynamic> team) async {
    final id = team['teamId'].toString();
    final nameController = TextEditingController(text: team['teamName'].toString());
    final shortController = TextEditingController(text: team['shortName'].toString());
    XFile? pickedLogo;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Edit Team'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Team Name', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: shortController,
                  textCapitalization: TextCapitalization.characters,
                  maxLength: 5,
                  decoration: const InputDecoration(labelText: 'Short Name', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    _selectedLogoPreview(pickedLogo),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.image),
                        label: Text(pickedLogo == null ? 'Change Logo' : 'Logo Selected'),
                        onPressed: () async {
                          final file = await _chooseLogo();
                          if (file != null) setDialogState(() => pickedLogo = file);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Save')),
          ],
        ),
      ),
    );

    if (result == true) {
      final newName = nameController.text.trim();
      final newShort = shortController.text.trim();
      if (newName.isEmpty || newShort.isEmpty) {
        _message('Team Name and Short Name are required.');
      } else {
        setState(() => _busy = true);
        try {
          await _service.updateTeam(teamId: id, teamName: newName, shortName: newShort);
          if (pickedLogo != null) {
            final url = await _uploadLogo(pickedLogo!, id);
            await _service.updateTeamLogo(id, url);
          }
          if (mounted) setState(_reload);
          _message('Team updated successfully.', success: true);
        } catch (e) {
          _message('Error updating team: $e');
        } finally {
          if (mounted) setState(() => _busy = false);
        }
      }
    }
    nameController.dispose();
    shortController.dispose();
  }

  Future<void> _deleteTeam(String id, String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Team'),
        content: Text('Delete "$name"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _service.deleteTeam(id);
      if (mounted) setState(_reload);
      _message('Team deleted.', success: true);
    } catch (e) {
      _message('Error deleting team: $e');
    }
  }

  void _message(String text, {bool success = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), backgroundColor: success ? Colors.green : Colors.red),
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _short.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFFF4F6FA),
        appBar: AppBar(
          title: const Text('Manage Teams'),
          backgroundColor: const Color(0xFF087F5B),
          foregroundColor: Colors.white,
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.tournamentName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    const Text('Add and manage tournament teams.'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text('Add New Team', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    TextField(
                      controller: _name,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(labelText: 'Team Name', hintText: 'e.g. UNI Kings', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _short,
                      textCapitalization: TextCapitalization.characters,
                      maxLength: 5,
                      decoration: const InputDecoration(labelText: 'Short Name', hintText: 'e.g. UNI', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _selectedLogoPreview(_logo, size: 48),
                        const SizedBox(width: 12),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _busy ? null : _pickLogo,
                            icon: const Icon(Icons.image),
                            label: Text(_logo == null ? 'Select Team Logo' : 'Change Logo'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: _busy ? null : _addTeam,
                        icon: _busy
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Icon(Icons.add),
                        label: Text(_busy ? 'Saving...' : 'Add Team'),
                        style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF087F5B), foregroundColor: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            const Text('Tournament Teams', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _teams,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) return Text('Unable to load teams: ${snapshot.error}');
                final teams = snapshot.data ?? [];
                if (teams.isEmpty) {
                  return const Card(
                    child: Padding(padding: EdgeInsets.all(18), child: Center(child: Text('No teams added yet.'))),
                  );
                }
                return Column(
                  children: teams.map((team) {
                    final id = team['teamId'].toString();
                    final logo = team['logoUrl'].toString();
                    return Card(
                      child: ListTile(
                        leading: logo.isNotEmpty
                            ? Image.network(
                                logo,
                                width: 48,
                                height: 48,
                                fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => const Icon(Icons.groups, size: 40, color: Color(0xFF087F5B)),
                              )
                            : const Icon(Icons.groups, size: 40, color: Color(0xFF087F5B)),
                        title: Text(team['teamName'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text('Short Name: ${team['shortName']}'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Edit Team',
                              icon: const Icon(Icons.edit_outlined, color: Color(0xFF087F5B)),
                              onPressed: _busy ? null : () => _editTeam(team),
                            ),
                            IconButton(
                              tooltip: 'Delete Team',
                              icon: const Icon(Icons.delete_outline, color: Colors.red),
                              onPressed: _busy ? null : () => _deleteTeam(id, team['teamName'].toString()),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          ],
        ),
      );
}
