import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class EmergencyContact {
  EmergencyContact({
    required this.id,
    required this.name,
    required this.relationship,
    required this.phone,
  });

  final String id;
  final String name;
  final String relationship;
  final String phone;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'relationship': relationship,
        'phone': phone,
      };

  factory EmergencyContact.fromJson(Map<String, dynamic> json) {
    return EmergencyContact(
      id: json['id']?.toString() ?? DateTime.now().millisecondsSinceEpoch.toString(),
      name: json['name']?.toString() ?? '',
      relationship: json['relationship']?.toString() ?? 'Emergency contact',
      phone: json['phone']?.toString() ?? '',
    );
  }

  EmergencyContact copyWith({
    String? id,
    String? name,
    String? relationship,
    String? phone,
  }) {
    return EmergencyContact(
      id: id ?? this.id,
      name: name ?? this.name,
      relationship: relationship ?? this.relationship,
      phone: phone ?? this.phone,
    );
  }
}

class SafetySettings {
  const SafetySettings({
    this.autoShare = true,
    this.emergencyAlerts = true,
    this.followMyDelivery = false,
    this.verifyRider = true,
  });

  final bool autoShare;
  final bool emergencyAlerts;
  final bool followMyDelivery;
  final bool verifyRider;

  SafetySettings copyWith({
    bool? autoShare,
    bool? emergencyAlerts,
    bool? followMyDelivery,
    bool? verifyRider,
  }) {
    return SafetySettings(
      autoShare: autoShare ?? this.autoShare,
      emergencyAlerts: emergencyAlerts ?? this.emergencyAlerts,
      followMyDelivery: followMyDelivery ?? this.followMyDelivery,
      verifyRider: verifyRider ?? this.verifyRider,
    );
  }

  Map<String, dynamic> toJson() => {
        'auto_share': autoShare,
        'emergency_alerts': emergencyAlerts,
        'follow_delivery': followMyDelivery,
        'verify_rider': verifyRider,
      };

  factory SafetySettings.fromJson(Map<String, dynamic> json) {
    return SafetySettings(
      autoShare: json['auto_share'] as bool? ?? true,
      emergencyAlerts: json['emergency_alerts'] as bool? ?? true,
      followMyDelivery: json['follow_delivery'] as bool? ?? false,
      verifyRider: json['verify_rider'] as bool? ?? true,
    );
  }
}

class SafetyPreferences {
  SafetyPreferences._();
  static final SafetyPreferences instance = SafetyPreferences._();

  static const String _contactsKey = 'caplog_safety_emergency_contacts';
  static const String _settingsKey = 'caplog_safety_settings';

  Future<List<EmergencyContact>> loadContacts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_contactsKey);
      if (raw == null || raw.trim().isEmpty) {
        return const [];
      }
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((item) => EmergencyContact.fromJson(Map<String, dynamic>.from(item)))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<void> saveContacts(List<EmergencyContact> contacts) async {
    final prefs = await SharedPreferences.getInstance();
    final jsonList = contacts.map((c) => c.toJson()).toList();
    await prefs.setString(_contactsKey, jsonEncode(jsonList));
  }

  Future<void> addContact(EmergencyContact contact) async {
    final list = (await loadContacts()).toList();
    list.add(contact);
    await saveContacts(list);
  }

  Future<void> removeContact(String id) async {
    final list = (await loadContacts()).toList();
    list.removeWhere((c) => c.id == id);
    await saveContacts(list);
  }

  Future<SafetySettings> loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_settingsKey);
      if (raw == null || raw.trim().isEmpty) {
        return const SafetySettings();
      }
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return SafetySettings.fromJson(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {}
    return const SafetySettings();
  }

  Future<void> saveSettings(SafetySettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_settingsKey, jsonEncode(settings.toJson()));
  }
}
