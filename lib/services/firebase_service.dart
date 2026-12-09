
import 'package:firebase_database/firebase_database.dart';

class FirebaseService {
  final DatabaseReference _database =
      FirebaseDatabase.instance.ref();

  // Save Tournament to Firebase
  Future<String> saveTournament({
    required String tournamentName,
    required int tournamentYear,
    required DateTime startDate,
  }) async {
    final DatabaseReference tournamentRef =
        _database.child('tournaments').push();

    final String tournamentId = tournamentRef.key!;

    final Map<String, dynamic> tournamentData = {
      'tournamentId': tournamentId,
      'tournamentName': tournamentName,
      'tournamentYear': tournamentYear,
      'startDate': startDate.toIso8601String(),
      'createdAt': ServerValue.timestamp,
      'status': 'active',
    };

    await tournamentRef.set(tournamentData);

    return tournamentId;
  }

  // Get Tournament List
  Future<DataSnapshot> getTournaments() async {
    return await _database.child('tournaments').get();
  }

  // Get Specific Tournament
  Future<DataSnapshot> getTournament(String tournamentId) async {
    return await _database
        .child('tournaments')
        .child(tournamentId)
        .get();
  }

  // Update Tournament
  Future<void> updateTournament({
    required String tournamentId,
    required String tournamentName,
    required int tournamentYear,
    required DateTime startDate,
  }) async {
    final Map<String, dynamic> updatedData = {
      'tournamentName': tournamentName,
      'tournamentYear': tournamentYear,
      'startDate': startDate.toIso8601String(),
      'updatedAt': ServerValue.timestamp,
    };

    await _database
        .child('tournaments')
        .child(tournamentId)
        .update(updatedData);
  }

  // Delete Tournament
  Future<void> deleteTournament(String tournamentId) async {
    await _database
        .child('tournaments')
        .child(tournamentId)
        .remove();
  }
}
