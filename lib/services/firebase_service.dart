import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/logger.dart';
import '../firebase_options.dart';

// ── Providers ──

/// Provides the [FirebaseAuth] instance.
final firebaseAuthProvider = Provider<FirebaseAuth>((ref) {
  return FirebaseAuth.instance;
});

/// Provides the [FirebaseFirestore] instance.
final firestoreProvider = Provider<FirebaseFirestore>((ref) {
  return FirebaseFirestore.instance;
});

/// Provides the [FirebaseDatabase] instance.
final realtimeDbProvider = Provider<FirebaseDatabase>((ref) {
  final app = Firebase.app();
  if (app.options.databaseURL != null) {
    return FirebaseDatabase.instanceFor(
      app: app,
      databaseURL: app.options.databaseURL!,
    );
  }
  return FirebaseDatabase.instance;
});

/// Initializes Firebase. Call once in `main()`.
Future<void> initFirebase() async {
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  Log.i('FirebaseService', 'Firebase initialized');
}
