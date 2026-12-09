import 'package:flutter/material.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';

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
  final DatabaseReference _database = FirebaseDatabase.instance.ref();
  final FirebaseStorage _storage = FirebaseStorage.instance;
  final ImagePicker _imagePicker = ImagePicker();

  final TextEditingController _teamNameController =
      TextEditingController();

  final TextEditingController _shortNameController =
      TextEditingController();

  XFile? _selectedLogo;

  bool _isSaving = false;
  bool _isUploadingLogo = false;

  DatabaseReference get _teamsRef {
    return _database
        .child('tournaments')
        .child(widget.tournamentId)
        .child('teams');
  }

  // Select team logo from gallery
  Future<XFile?> _pickLogo() async {
    try {
      final XFile? image = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 90,
        maxWidth: 1024,
        maxHeight: 1024,
      );

      return image;
    } catch (error) {
      if (!mounted) return null;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to select image: $error'),
          backgroundColor: Colors.red,
        ),
      );

      return null;
    }
  }

  // Select logo for a new team
  Future<void> _selectNewTeamLogo() async {
    final XFile? image = await _pickLogo();

    if (image == null || !mounted) return;

    setState(() {
      _selectedLogo = image;
    });
  }

  // Upload logo to Firebase Storage
  Future<String> _uploadLogo(
    XFile image,
    String teamId,
  ) async {
    final String fileName = image.name;
    final String extension = fileName.contains('.')
        ? fileName.split('.').last.toLowerCase()
        : 'jpg';

    final Reference logoRef = _storage
        .ref()
        .child('tournaments')
        .child(widget.tournamentId)
        .child('teams')
        .child(teamId)
        .child('logo_${DateTime.now().millisecondsSinceEpoch}.$extension');

    final SettableMetadata metadata = SettableMetadata(
      contentType: image.mimeType ?? 'image/$extension',
    );

    await logoRef.putData(
      await image.readAsBytes(),
      metadata,
    );

    return await logoRef.getDownloadURL();
  }

  // Add new team
  Future<void> _addTeam() async {
    final String teamName = _teamNameController.text.trim();
    final String shortName = _shortNameController.text.trim();

    if (teamName.isEmpty || shortName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter Team Name and Short Name'),
        ),
      );
      return;
    }

    setState(() {
      _isSaving = true;
    });

    try {
      final DatabaseReference teamRef = _teamsRef.push();
      final String teamId = teamRef.key!;

      String logoUrl = '';

      if (_selectedLogo != null) {
        logoUrl = await _uploadLogo(
          _selectedLogo!,
          teamId,
        );
      }

      await teamRef.set({
        'teamId': teamId,
        'teamName': teamName,
        'shortName': shortName.toUpperCase(),
        'logoUrl': logoUrl,
        'createdAt': ServerValue.timestamp,
      });

      _teamNameController.clear();
      _shortNameController.clear();

      if (!mounted) return;

      setState(() {
        _selectedLogo = null;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Team added successfully'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error adding team: $error'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  // Change or upload logo for an existing team
  Future<void> _changeTeamLogo(String teamId) async {
    final XFile? image = await _pickLogo();

    if (image == null || !mounted) return;

    setState(() {
      _isUploadingLogo = true;
    });

    try {
      final String logoUrl = await _uploadLogo(
        image,
        teamId,
      );

      await _teamsRef.child(teamId).update({
        'logoUrl': logoUrl,
      });

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Team logo updated successfully'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error uploading logo: $error'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isUploadingLogo = false;
        });
      }
    }
  }

  // Delete team
  Future<void> _deleteTeam(
    String teamId,
    String teamName,
  ) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Team'),
        content: Text(
          'Are you sure you want to delete "$teamName"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'Delete',
              style: TextStyle(color: Colors.red),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      await _teamsRef.child(teamId).remove();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Team deleted successfully'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error deleting team: $error'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  @override
  void dispose() {
    _teamNameController.dispose();
    _shortNameController.dispose();
    super.dispose();
  }

  // Team logo preview
  Widget _logoPreview({
    String? logoUrl,
    XFile? selectedImage,
    double size = 48,
  }) {
    ImageProvider? imageProvider;

    if (selectedImage != null) {
      imageProvider = NetworkImage(
        selectedImage.path,
      );
    } else if (logoUrl != null && logoUrl.isNotEmpty) {
      imageProvider = NetworkImage(logoUrl);
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFFE0F2E9),
        borderRadius: BorderRadius.circular(8),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: imageProvider != null
            ? Image(
                image: imageProvider,
                width: size,
                height: size,
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) {
                  return const Icon(
                    Icons.groups,
                    color: Color(0xFF087F5B),
                  );
                },
              )
            : const Icon(
                Icons.groups,
                color: Color(0xFF087F5B),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),

      appBar: AppBar(
        title: const Text(
          'Manage Teams',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: const Color(0xFF087F5B),
        foregroundColor: Colors.white,
      ),

      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),

        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Tournament information
            Card(
              elevation: 2,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.emoji_events,
                      size: 40,
                      color: Color(0xFF087F5B),
                    ),

                    const SizedBox(height: 10),

                    Text(
                      widget.tournamentName,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 6),

                    const Text(
                      'Add and manage tournament teams.',
                      style: TextStyle(color: Colors.grey),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 20),

            const Text(
              'Add New Team',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 12),

            // Add team form
            Card(
              elevation: 2,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    TextField(
                      controller: _teamNameController,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Team Name',
                        hintText: 'e.g. UNI Kings',
                        prefixIcon: Icon(Icons.groups),
                        border: OutlineInputBorder(),
                      ),
                    ),

                    const SizedBox(height: 12),

                    TextField(
                      controller: _shortNameController,
                      textCapitalization: TextCapitalization.characters,
                      maxLength: 5,
                      decoration: const InputDecoration(
                        labelText: 'Short Name',
                        hintText: 'e.g. UNI',
                        prefixIcon: Icon(Icons.short_text),
                        border: OutlineInputBorder(),
                      ),
                    ),

                    const SizedBox(height: 8),

                    // Logo picker
                    Row(
                      children: [
                        _logoPreview(
                          selectedImage: _selectedLogo,
                          size: 48,
                        ),

                        const SizedBox(width: 12),

                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _isSaving
                                ? null
                                : _selectNewTeamLogo,
                            icon: const Icon(Icons.image),
                            label: Text(
                              _selectedLogo == null
                                  ? 'Select Team Logo'
                                  : 'Change Selected Logo',
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 16),

                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: _isSaving ? null : _addTeam,
                        icon: _isSaving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.add),
                        label: Text(
                          _isSaving ? 'Saving...' : 'Add Team',
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF087F5B),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            vertical: 14,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 24),

            const Text(
              'Tournament Teams',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 12),

            // Live teams list from Firebase
            StreamBuilder<DatabaseEvent>(
              stream: _teamsRef.onValue,

              builder: (context, snapshot) {
                if (snapshot.connectionState ==
                    ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(),
                  );
                }

                if (snapshot.hasError) {
                  return Center(
                    child: Text(
                      'Unable to load teams.\n${snapshot.error}',
                      textAlign: TextAlign.center,
                    ),
                  );
                }

                final data = snapshot.data?.snapshot.value;

                if (data == null) {
                  return const Card(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Center(
                        child: Text(
                          'No teams added yet.',
                          style: TextStyle(color: Colors.grey),
                        ),
                      ),
                    ),
                  );
                }

                final List<Map<String, dynamic>> teams = [];

                if (data is Map) {
                  data.forEach((key, value) {
                    if (value is Map) {
                      teams.add({
                        'teamId': key.toString(),
                        'teamName':
                            value['teamName'] ?? 'Unnamed Team',
                        'shortName': value['shortName'] ?? '',
                        'logoUrl': value['logoUrl'] ?? '',
                      });
                    }
                  });
                }

                if (teams.isEmpty) {
                  return const Center(
                    child: Text('No teams added yet.'),
                  );
                }

                return ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: teams.length,

                  itemBuilder: (context, index) {
                    final team = teams[index];

                    final String teamId =
                        team['teamId'].toString();

                    final String teamName =
                        team['teamName'].toString();

                    final String shortName =
                        team['shortName'].toString();

                    final String logoUrl =
                        team['logoUrl'].toString();

                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),

                      child: ListTile(
                        contentPadding:
                            const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),

                        // Logo fixed at 48 x 48
                        leading: _logoPreview(
                          logoUrl: logoUrl,
                          size: 48,
                        ),

                        title: Text(
                          teamName,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        subtitle: Text(
                          'Short Name: $shortName',
                        ),

                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Change logo
                            IconButton(
                              tooltip: 'Change Team Logo',
                              icon: const Icon(
                                Icons.image_outlined,
                                color: Color(0xFF087F5B),
                              ),
                              onPressed: _isUploadingLogo
                                  ? null
                                  : () {
                                      _changeTeamLogo(teamId);
                                    },
                            ),

                            // Delete team
                            IconButton(
                              tooltip: 'Delete Team',
                              icon: const Icon(
                                Icons.delete_outline,
                                color: Colors.red,
                              ),
                              onPressed: () {
                                _deleteTeam(
                                  teamId,
                                  teamName,
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}