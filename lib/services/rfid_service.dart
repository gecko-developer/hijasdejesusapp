import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class RFIDCard {
  final String id;
  final String rfidId;
  final String userId;
  final String userEmail;
  final DateTime linkedAt;
  final DateTime updatedAt;

  RFIDCard({
    required this.id,
    required this.rfidId,
    required this.userId,
    required this.userEmail,
    required this.linkedAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'rfidId': rfidId,
      'userId': userId,
      'userEmail': userEmail,
      'linkedAt': Timestamp.fromDate(linkedAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
    };
  }

  factory RFIDCard.fromMap(Map<String, dynamic> map, String documentId) {
    return RFIDCard(
      id: documentId,
      rfidId: map['rfidId'] ?? '',
      userId: map['userId'] ?? '',
      userEmail: map['userEmail'] ?? '',
      linkedAt: (map['linkedAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      updatedAt: (map['updatedAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }
}

class RFIDService {
  static final RFIDService _instance = RFIDService._internal();
  factory RFIDService() => _instance;
  RFIDService._internal();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  /// 🔗 Link RFID card to current user (only one card per user)
  Future<String> linkRFIDCard(String rfidId) async {
    final user = _auth.currentUser;
    if (user == null) throw Exception('No authenticated user');

    try {
      final formattedRfidId = _formatRFIDId(rfidId);
      
      // Check if user already has an RFID card linked (in user_tokens doc)
      final userDocRef = _firestore.collection('user_tokens').doc(user.uid);
      final userDoc = await userDocRef.get();
      final data = userDoc.data();
      final rfidCardsRaw = data?['rfidCards'];
      
      // Safely handle rfidCards - it might not be an array
      List<dynamic> rfidCards = [];
      if (rfidCardsRaw is List) {
        rfidCards = rfidCardsRaw;
      } else if (rfidCardsRaw != null) {
        print('⚠️ rfidCards is not a list, found: ${rfidCardsRaw.runtimeType}');
        // If it's not a list, treat it as empty and we'll overwrite it
      }
      
      if (rfidCards.isNotEmpty) {
        throw Exception('You already have an RFID card linked. Please unlink your current card first.');
      }

      // Check if this RFID card is already linked to another user
      final allUserDocs = await _firestore.collection('user_tokens').get();
      for (final doc in allUserDocs.docs) {
        final docData = doc.data();
        final cardsRaw = docData['rfidCards'];
        List<dynamic> cards = [];
        if (cardsRaw is List) {
          cards = cardsRaw;
        }
        
        for (final card in cards) {
          if (card is Map && card['rfidId'] == formattedRfidId && doc.id != user.uid) {
            throw Exception('This RFID card is already linked to another user.');
          }
        }
      }

      // Create new RFID card entry
      final rfidCard = {
        'rfidId': formattedRfidId,
        'userId': user.uid,
        'userEmail': user.email ?? '',
        'linkedAt': Timestamp.fromDate(DateTime.now()),
        'updatedAt': Timestamp.fromDate(DateTime.now()),
      };

      // Add to rfidCards array in user_tokens doc
      await userDocRef.set({
        'rfidCards': [rfidCard],
      }, SetOptions(merge: true));
      
      print('✅ RFID card $formattedRfidId linked to user ${user.email}');
      return formattedRfidId;
    } catch (e) {
      print('❌ Error linking RFID card: $e');
      rethrow;
    }
  }

  /// 🔓 Unlink current user's RFID card
  Future<void> unlinkCurrentUserRFIDCard() async {
    final user = _auth.currentUser;
    if (user == null) throw Exception('No authenticated user');

    try {
      final userDocRef = _firestore.collection('user_tokens').doc(user.uid);
      final userDoc = await userDocRef.get();
      final data = userDoc.data();
      final rfidCardsRaw = data?['rfidCards'];
      
      List<dynamic> rfidCards = [];
      if (rfidCardsRaw is List) {
        rfidCards = rfidCardsRaw;
      }

      if (rfidCards.isEmpty) {
        throw Exception('No RFID card is linked to your account.');
      }

      // Remove all RFID cards from the array
      await userDocRef.set({
        'rfidCards': [],
      }, SetOptions(merge: true));

      print('✅ RFID card unlinked from user ${user.email}');
    } catch (e) {
      print('❌ Error unlinking RFID card: $e');
      rethrow;
    }
  }

  /// 📖 Get current user's linked RFID card
  Future<RFIDCard?> getCurrentUserRFIDCard() async {
    final user = _auth.currentUser;
    if (user == null) return null;

    try {
      final userDoc = await _firestore.collection('user_tokens').doc(user.uid).get();
      final data = userDoc.data();
      final rfidCardsRaw = data?['rfidCards'];
      
      List<dynamic> rfidCards = [];
      if (rfidCardsRaw is List) {
        rfidCards = rfidCardsRaw;
      }

      if (rfidCards.isEmpty) return null;

      // Take the first card (assuming one per user)
      final cardData = rfidCards.first;
      // Support legacy entries where the array may contain a plain string
      if (cardData is String) {
        final rfidId = cardData;
        return RFIDCard(
          id: user.uid,
          rfidId: rfidId,
          userId: user.uid,
          userEmail: user.email ?? '',
          linkedAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
      }

      if (cardData is! Map<String, dynamic>) {
        print('⚠️ RFID card data is not a map or string: ${cardData.runtimeType}');
        return null;
      }

      return RFIDCard(
        id: user.uid, // Use user uid as id since it's in user_tokens
        rfidId: cardData['rfidId'] ?? '',
        userId: cardData['userId'] ?? '',
        userEmail: cardData['userEmail'] ?? '',
        linkedAt: (cardData['linkedAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
        updatedAt: (cardData['updatedAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      );
    } catch (e) {
      print('❌ Error getting user RFID card: $e');
      return null;
    }
  }

  /// 🔍 Check if user has an RFID card linked
  Future<bool> hasRFIDCardLinked() async {
    final card = await getCurrentUserRFIDCard();
    return card != null;
  }

  /// 🆔 Find user by RFID card ID
  Future<String?> getUserIdByRFIDCard(String rfidId) async {
    try {
      final formattedRfidId = _formatRFIDId(rfidId);
      
      final allUserDocs = await _firestore.collection('user_tokens').get();
      for (final doc in allUserDocs.docs) {
        final docData = doc.data();
        final cardsRaw = docData['rfidCards'];
        List<dynamic> cards = [];
        if (cardsRaw is List) {
          cards = cardsRaw;
        }
        
        for (final card in cards) {
          String? candidateId;
          if (card is String) {
            candidateId = card;
          } else if (card is Map && card['rfidId'] != null) {
            candidateId = card['rfidId'];
          }

          if (candidateId != null && candidateId == formattedRfidId) {
            return doc.id; // Return the user id
          }
        }
      }
      return null;
    } catch (e) {
      print('❌ Error finding user by RFID card: $e');
      return null;
    }
  }

  /// 🔄 Update RFID card with new card ID (replace existing)
  Future<void> updateRFIDCard(String newRfidId) async {
    final user = _auth.currentUser;
    if (user == null) throw Exception('No authenticated user');

    try {
      final formattedRfidId = _formatRFIDId(newRfidId);
      
      // Check if the new RFID card is already linked to another user
      final allUserDocs = await _firestore.collection('user_tokens').get();
      for (final doc in allUserDocs.docs) {
        final docData = doc.data();
        final cardsRaw = docData['rfidCards'];
        List<dynamic> cards = [];
        if (cardsRaw is List) {
          cards = cardsRaw;
        }
        for (final card in cards) {
          String? candidateId;
          if (card is String) candidateId = card;
          else if (card is Map && card['rfidId'] != null) candidateId = card['rfidId'];

          if (candidateId != null && candidateId == formattedRfidId && doc.id != user.uid) {
            throw Exception('This RFID card is already linked to another user.');
          }
        }
      }

      // Get current user's RFID card
      final userDocRef = _firestore.collection('user_tokens').doc(user.uid);
      final userDoc = await userDocRef.get();
      final data = userDoc.data();
      final rfidCardsRaw = data?['rfidCards'];
      
      List<dynamic> rfidCards = [];
      if (rfidCardsRaw is List) {
        rfidCards = rfidCardsRaw;
      }

      if (rfidCards.isEmpty) {
        // No existing card, create new one
        await linkRFIDCard(newRfidId);
      } else {
        // Update existing card in the array
        final existingCard = rfidCards.first;
        DateTime linkedAt = DateTime.now();
        if (existingCard is Map && existingCard['linkedAt'] is Timestamp) {
          linkedAt = (existingCard['linkedAt'] as Timestamp).toDate();
        }
        
        final updatedCard = {
          'rfidId': formattedRfidId,
          'userId': user.uid,
          'userEmail': user.email ?? '',
          'linkedAt': Timestamp.fromDate(linkedAt),
          'updatedAt': Timestamp.fromDate(DateTime.now()),
        };
        await userDocRef.set({
          'rfidCards': [updatedCard], // Replace the array with updated card
        }, SetOptions(merge: true));
      }

      print('✅ RFID card updated to $formattedRfidId for user ${user.email}');
    } catch (e) {
      print('❌ Error updating RFID card: $e');
      rethrow;
    }
  }

  /// 🗑️ Delete all RFID data for user (for account deletion)
  Future<void> deleteUserRFIDData() async {
    final user = _auth.currentUser;
    if (user == null) return;

    try {
      final userDocRef = _firestore.collection('user_tokens').doc(user.uid);
      await userDocRef.set({
        'rfidCards': [],
      }, SetOptions(merge: true));

      print('✅ All RFID data deleted for user ${user.email}');
    } catch (e) {
      print('❌ Error deleting user RFID data: $e');
      rethrow;
    }
  }

  /// 🔧 Format RFID ID to consistent format
  /// 🔧 Format RFID ID to consistent format
  String _formatRFIDId(String input) {
    String s = input.trim().toUpperCase();

    // If the input already contains the CARD_ prefix, clean only the suffix
    if (s.startsWith('CARD_')) {
      final suffix = s.substring(5);
      final cleaned = suffix.replaceAll(RegExp(r'[^A-Z0-9]'), '');
      return 'CARD_$cleaned';
    }

    // If input starts with 'CARD' without underscore, handle similarly
    if (s.startsWith('CARD')) {
      final suffix = s.substring(4);
      final cleaned = suffix.replaceAll(RegExp(r'[^A-Z0-9]'), '');
      return 'CARD_$cleaned';
    }

    // Normal path: clean whole input and add CARD_ prefix
  final cleaned = s.replaceAll(RegExp(r'[^A-Z0-9]'), '');
    return 'CARD_$cleaned';
  }

  /// 📊 Get RFID card statistics (for admin)
  Future<Map<String, dynamic>> getRFIDCardStats() async {
    try {
      final allUserDocs = await _firestore.collection('user_tokens').get();
      int totalCards = 0;
      int recentlyAdded = 0;
      
      for (final doc in allUserDocs.docs) {
        final docData = doc.data();
        final cardsRaw = docData['rfidCards'];
        List<dynamic> cards = [];
        if (cardsRaw is List) {
          cards = cardsRaw;
        }
        
        totalCards += cards.length;
        for (final card in cards) {
          if (card is Map) {
            final linkedAt = (card['linkedAt'] as Timestamp?)?.toDate();
            if (linkedAt != null && linkedAt.isAfter(DateTime.now().subtract(Duration(days: 7)))) {
              recentlyAdded++;
            }
          }
        }
      }
      
      return {
        'totalCards': totalCards,
        'recentlyAdded': recentlyAdded,
      };
    } catch (e) {
      print('❌ Error getting RFID stats: $e');
      return {'totalCards': 0, 'recentlyAdded': 0};
    }
  }
}
