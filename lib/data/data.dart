/// Offline-first data layer barrel exporting in-memory Preview/test repositories,
/// Cloud Firestore (`garage-db`) repository, lossless Timestamp mappers,
/// non-PII error diagnostics, and cross-platform Firebase Auth repository.
library;

export 'auth/firebase_auth_repository.dart';
export 'auth/web_origin_guard.dart';
export 'firestore/firestore_error_info.dart';
export 'firestore/firestore_garage_repository.dart';
export 'firestore/firestore_mappers.dart';
export 'memory/fake_auth_repository.dart';
export 'memory/in_memory_attachment_repository.dart';
export 'memory/in_memory_garage_repository.dart';
export 'storage/firebase_storage_attachment_repository.dart';
export 'workspace_ordering.dart';
