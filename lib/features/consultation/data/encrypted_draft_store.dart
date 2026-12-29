// File: lib/features/consultation/data/encrypted_draft_store.dart
// Purpose: Encrypted local storage for consultation drafts and per-doctor mode preferences.

import 'dart:convert';

import 'package:amplify_secure_storage/amplify_secure_storage.dart';

import '../domain/consultation_models.dart';

/// Abstraction for encrypted local key-value storage so tests can run in memory.
abstract class SecureKvStore {
  /// Writes an encrypted string value for [key].
  Future<void> write(String key, String value);

  /// Reads a decrypted string value for [key], or `null` if absent.
  Future<String?> read(String key);

  /// Deletes [key].
  Future<void> delete(String key);
}

/// Platform-encrypted storage backed by `AmplifySecureStorage` (DPAPI/Keychain/Keystore).
class AmplifyEncryptedKvStore implements SecureKvStore {
  /// Creates an [AmplifyEncryptedKvStore].
  AmplifyEncryptedKvStore()
    : _storage = AmplifySecureStorage.factoryFrom()(
        AmplifySecureStorageScope.awsCognitoAuthPlugin,
      );

  final AmplifySecureStorageInterface _storage;
  static const _prefix = 'veayos_vault_';

  @override
  Future<void> write(String key, String value) async =>
      await _storage.write(key: '$_prefix$key', value: value);

  @override
  Future<String?> read(String key) async =>
      await _storage.read(key: '$_prefix$key');

  @override
  Future<void> delete(String key) async =>
      await _storage.delete(key: '$_prefix$key');
}

/// In-memory store for deterministic widget/unit tests.
class InMemorySecureKvStore implements SecureKvStore {
  final Map<String, String> _map = {};

  @override
  Future<void> write(String key, String value) async => _map[key] = value;

  @override
  Future<String?> read(String key) async => _map[key];

  @override
  Future<void> delete(String key) async => _map.remove(key);
}

/// Manages encrypted local consultation drafts, sync queue keys, and per-doctor note mode.
class EncryptedDraftStore {
  /// Creates an [EncryptedDraftStore].
  EncryptedDraftStore(this._kv);

  final SecureKvStore _kv;

  static const _queueKey = 'queued_consult_draft_keys';

  String _draftKey(String clinicId, String patientId) =>
      'draft_${clinicId}_$patientId';

  String _modeKey(String doctorId) => 'note_mode_$doctorId';
  String _favKey(String doctorId) => 'fav_meds_$doctorId';

  /// Saves the doctor's favourite medicine IDs locally in encrypted storage.
  Future<void> saveDoctorFavouriteMedicines(
    String doctorId,
    Set<String> medicineIds,
  ) => _kv.write(_favKey(doctorId), jsonEncode(medicineIds.toList()));

  /// Reads the doctor's favourite medicine IDs.
  Future<Set<String>> loadDoctorFavouriteMedicines(String doctorId) async {
    final raw = await _kv.read(_favKey(doctorId));
    if (raw == null || raw.isEmpty) return <String>{};
    return (jsonDecode(raw) as List<dynamic>).map((e) => e.toString()).toSet();
  }

  /// Saves the doctor's preferred Structured vs Free-text mode locally.
  Future<void> saveDoctorNoteMode(String doctorId, ConsultationNoteMode mode) =>
      _kv.write(_modeKey(doctorId), mode.wireValue);

  /// Reads the doctor's remembered Structured vs Free-text mode.
  Future<ConsultationNoteMode> loadDoctorNoteMode(String doctorId) async {
    final val = await _kv.read(_modeKey(doctorId));
    return ConsultationNoteMode.fromWire(val);
  }

  /// Encrypts and saves a consultation draft locally; tracks sync queue if [draft.queuedForSync].
  Future<void> saveDraft(String clinicId, ConsultationDraft draft) async {
    final key = _draftKey(clinicId, draft.patientId);
    await _kv.write(key, jsonEncode(draft.toJson()));

    final queued = await _loadQueuedKeys();
    if (draft.queuedForSync) {
      if (!queued.contains(key)) queued.add(key);
    } else {
      queued.remove(key);
    }
    await _kv.write(_queueKey, jsonEncode(queued));
  }

  /// Loads and decrypts an existing draft for `(clinicId, patientId)`.
  Future<ConsultationDraft?> loadDraft(
    String clinicId,
    String patientId,
  ) async {
    final raw = await _kv.read(_draftKey(clinicId, patientId));
    if (raw == null || raw.isEmpty) return null;
    return ConsultationDraft.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  /// Removes a draft from local encrypted storage (e.g. on Discard).
  Future<void> deleteDraft(String clinicId, String patientId) async {
    final key = _draftKey(clinicId, patientId);
    await _kv.delete(key);
    final queued = await _loadQueuedKeys();
    queued.remove(key);
    await _kv.write(_queueKey, jsonEncode(queued));
  }

  /// Returns all locally queued drafts waiting for online sync.
  Future<List<ConsultationDraft>> loadQueuedDrafts() async {
    final keys = await _loadQueuedKeys();
    final drafts = <ConsultationDraft>[];
    for (final k in keys) {
      final raw = await _kv.read(k);
      if (raw == null || raw.isEmpty) continue;
      drafts.add(
        ConsultationDraft.fromJson(jsonDecode(raw) as Map<String, dynamic>),
      );
    }
    return drafts;
  }

  Future<List<String>> _loadQueuedKeys() async {
    final raw = await _kv.read(_queueKey);
    if (raw == null || raw.isEmpty) return <String>[];
    return (jsonDecode(raw) as List<dynamic>).map((e) => e.toString()).toList();
  }
}
