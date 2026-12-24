import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'config/app_constants.dart';
import 'config/firebase_config.dart';
import 'data/data.dart';
import 'domain/domain.dart';
import 'services/android_notification_service.dart';
import 'services/export_delivery.dart';
import 'services/notification_service.dart';
import 'services/web_noop_notification_service.dart';
import 'state/app_controller.dart';
import 'ui/shell/app_shell.dart';
import 'ui/theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await FirebaseConfig.initializeIfConfigured();
  } catch (_) {
    // Graceful fallback: app boots in local Preview Mode if cloud config is
    // unavailable on the current platform.
  }
  runApp(const GarageApp());
}

/// Root Garage application widget accepting optional dependency injection hooks
/// so widget and E2E tests can drive the real app deterministically offline.
class GarageApp extends StatefulWidget {
  const GarageApp({
    super.key,
    this.authRepository,
    this.cloudRepository,
    this.previewRepository,
    this.cloudAttachmentRepository,
    this.previewAttachmentRepository,
    this.notificationScheduler,
    this.fileExportPlatform,
    this.clock,
  });

  final AuthRepository? authRepository;
  final GarageRepository? cloudRepository;
  final GarageRepository? previewRepository;
  final AttachmentRepository? cloudAttachmentRepository;
  final AttachmentRepository? previewAttachmentRepository;
  final NotificationScheduler? notificationScheduler;
  final FileExportPlatform? fileExportPlatform;
  final DateTime Function()? clock;

  @override
  State<GarageApp> createState() => _GarageAppState();
}

class _GarageAppState extends State<GarageApp> {
  late final AppController _controller;

  FakeAuthRepository? _ownedFallbackAuth;
  InMemoryGarageRepository? _ownedFallbackCloud;
  InMemoryGarageRepository? _ownedPreviewRepo;

  @override
  void initState() {
    super.initState();
    final DateTime Function() resolvedClock = widget.clock ?? DateTime.now;
    final bool hasFirebase = FirebaseConfig.isInitialized;

    final AuthRepository resolvedAuth;
    if (widget.authRepository != null) {
      resolvedAuth = widget.authRepository!;
    } else if (hasFirebase) {
      resolvedAuth = FirebaseAuthRepository();
    } else {
      _ownedFallbackAuth = FakeAuthRepository();
      resolvedAuth = _ownedFallbackAuth!;
    }

    final GarageRepository resolvedCloud;
    if (widget.cloudRepository != null) {
      resolvedCloud = widget.cloudRepository!;
    } else if (hasFirebase) {
      resolvedCloud = FirestoreGarageRepository.fromFirebase(
        clock: resolvedClock,
      );
    } else {
      _ownedFallbackCloud = InMemoryGarageRepository(clock: resolvedClock);
      resolvedCloud = _ownedFallbackCloud!;
    }

    final GarageRepository resolvedPreview;
    if (widget.previewRepository != null) {
      resolvedPreview = widget.previewRepository!;
    } else {
      _ownedPreviewRepo = InMemoryGarageRepository.preview(
        clock: resolvedClock,
      );
      resolvedPreview = _ownedPreviewRepo!;
    }

    final AttachmentRepository resolvedCloudAttachments =
        widget.cloudAttachmentRepository ??
        (hasFirebase
            ? FirebaseStorageAttachmentRepository.fromFirebase(
                clock: resolvedClock,
              )
            : InMemoryAttachmentRepository(clock: resolvedClock));

    final AttachmentRepository resolvedPreviewAttachments =
        widget.previewAttachmentRepository ??
        InMemoryAttachmentRepository(clock: resolvedClock);

    final NotificationScheduler resolvedNotifications =
        widget.notificationScheduler ??
        ((!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
            ? AndroidNotificationService()
            : const WebNoopNotificationService());

    final FileExportPlatform resolvedExport =
        widget.fileExportPlatform ?? createFileExportPlatform();

    _controller = AppController(
      authRepository: resolvedAuth,
      cloudRepository: resolvedCloud,
      previewRepository: resolvedPreview,
      cloudAttachmentRepository: resolvedCloudAttachments,
      previewAttachmentRepository: resolvedPreviewAttachments,
      notificationScheduler: resolvedNotifications,
      fileExportPlatform: resolvedExport,
      clock: resolvedClock,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    final FakeAuthRepository? ownedAuth = _ownedFallbackAuth;
    final InMemoryGarageRepository? ownedCloud = _ownedFallbackCloud;
    final InMemoryGarageRepository? ownedPreview = _ownedPreviewRepo;
    if (ownedAuth != null) {
      unawaited(ownedAuth.dispose());
    }
    if (ownedCloud != null) {
      unawaited(ownedCloud.dispose());
    }
    if (ownedPreview != null) {
      unawaited(ownedPreview.dispose());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<AppController>.value(
      value: _controller,
      child: Consumer<AppController>(
        builder: (BuildContext context, AppController controller, _) {
          return MaterialApp(
            title: AppConstants.appTitle,
            debugShowCheckedModeBanner: false,
            themeMode: controller.state.flutterThemeMode,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            locale: const Locale('es', 'PE'),
            supportedLocales: const <Locale>[
              Locale('es', 'PE'),
              Locale('es'),
            ],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: const AppShell(),
          );
        },
      ),
    );
  }
}
