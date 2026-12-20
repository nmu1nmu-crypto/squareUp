import 'package:flutter/foundation.dart';
import 'package:flutter_contacts/flutter_contacts.dart' as fc;

/// Someone in the phone's address book: a name, and the first phone number
/// (else email) to send their invite to. Read on the phone only, never
/// uploaded.
class PhoneContact {
  const PhoneContact({required this.name, this.contact});
  final String name;
  final String? contact;
}

/// Whether the phone's contacts can be listed.
enum ContactsAccess { unavailable, notAsked, denied, granted }

/// Reads the phone's contacts. Swap [instance] in tests.
class PhoneContacts {
  static PhoneContacts instance = PhoneContacts();

  bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  Future<ContactsAccess> access() async {
    if (!_supported) return ContactsAccess.unavailable;
    try {
      return _map(
        await fc.FlutterContacts.permissions.check(fc.PermissionType.read),
      );
    } catch (_) {
      return ContactsAccess.unavailable; // No plugin (tests, desktop).
    }
  }

  /// Shows the system prompt (once); after a no, only Settings can allow it.
  Future<ContactsAccess> request() async {
    if (!_supported) return ContactsAccess.unavailable;
    try {
      return _map(
        await fc.FlutterContacts.permissions.request(fc.PermissionType.read),
      );
    } catch (_) {
      return ContactsAccess.unavailable;
    }
  }

  /// Opens this app's page in Settings, to allow contacts after a no.
  Future<void> openSettings() async {
    try {
      await fc.FlutterContacts.permissions.openSettings();
    } catch (_) {}
  }

  /// Everyone with a name, A to Z.
  Future<List<PhoneContact>> load() async {
    final all = await fc.FlutterContacts.getAll(
      properties: {fc.ContactProperty.phone, fc.ContactProperty.email},
    );
    final out = <PhoneContact>[
      for (final c in all)
        if ((c.displayName ?? '').trim().isNotEmpty)
          PhoneContact(
            name: c.displayName!.trim(),
            contact:
                c.phones.firstOrNull?.number ?? c.emails.firstOrNull?.address,
          ),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  static ContactsAccess _map(fc.PermissionStatus s) => switch (s) {
    fc.PermissionStatus.granted ||
    fc.PermissionStatus.limited => ContactsAccess.granted,
    fc.PermissionStatus.notDetermined => ContactsAccess.notAsked,
    _ => ContactsAccess.denied,
  };
}
