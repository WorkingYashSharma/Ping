import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_database/firebase_database.dart';
import '../core/utils/logger.dart';
import '../core/constants/app_constants.dart';

/// A one-time utility script to clean up orphaned messages in the Realtime Database.
/// 
/// How to use:
/// Call [cleanupOrphanedMessages] once from your `main()` method after Firebase initializes,
/// or hook it up to a temporary debug button in the UI.
/// Example: `await cleanupOrphanedMessages();`
Future<void> cleanupOrphanedMessages() async {
  const tag = 'CleanupScript';
  Log.i(tag, 'Starting RTDB cleanup...');
  
  final rtdb = FirebaseDatabase.instance;
  final firestore = FirebaseFirestore.instance;

  try {
    // 1. Get all messages from RTDB
    final snapshot = await rtdb.ref(AppConstants.rtdbMessages).get();
    if (!snapshot.exists) {
      Log.i(tag, 'No messages found in RTDB.');
      return;
    }

    final data = snapshot.value as Map<dynamic, dynamic>?;
    if (data == null) return;

    int deletedCount = 0;

    for (final roomId in data.keys) {
      final String roomIdStr = roomId.toString();
      
      // 2. Check if the room exists in Firestore
      final roomDoc = await firestore.collection(AppConstants.collectionRooms).doc(roomIdStr).get();
      
      // If the room doesn't exist OR it's marked as ended, delete the RTDB messages.
      if (!roomDoc.exists || roomDoc.data()?['status'] == 'ended') {
        Log.i(tag, 'Room $roomIdStr does not exist or is ended. Deleting orphaned messages...');
        await rtdb.ref('${AppConstants.rtdbMessages}/$roomIdStr').remove();
        deletedCount++;
      }
    }

    Log.i(tag, 'RTDB cleanup complete. Deleted messages for $deletedCount orphaned rooms.');
  } catch (e, stack) {
    Log.e(tag, 'Failed to run cleanup script', e, stack);
  }
}
