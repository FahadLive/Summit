import 'package:material_ui/material_ui.dart';
import 'package:flutter/widgets.dart';
import 'package:home_widget/home_widget.dart';

import 'config/app_config.dart';
import 'data/local_store.dart';
import 'screens/calendar_screen.dart';
import 'screens/home_screen.dart';
import 'screens/manage_screen.dart';
import 'screens/recovery_screen.dart';
import 'screens/timetable_screen.dart';
import 'services/app_update_service.dart';
import 'services/home_widget_service.dart';
import 'services/notification_service.dart';
import 'state/app_controller.dart';
import 'widgets/backup_actions.dart';

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb && Platform.isAndroid) {
    HomeWidget.registerInteractivityCallback(summitWidgetCallback);
  }
  runApp(const AttendApp());
}

class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 32});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/branding/logo.png',
      width: size,
      height: size,
      semanticLabel: 'App logo',
    );
  }
}

ThemeData buildTheme() {
  final radius = BorderRadius.circular(12);
  final shape = RoundedRectangleBorder(borderRadius: radius);
  const minSize = Size(0, 50);

  final scheme =
      ColorScheme.fromSeed(
        seedColor: AppColors.primary,
        brightness: Brightness.light,
      ).copyWith(
        primary: AppColors.primary,
        onPrimary: AppColors.onPrimary,
        surface: AppColors.surface,
        onSurface: AppColors.text,
        error: AppColors.absentText,
      );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.background,
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.background,
      foregroundColor: AppColors.text,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    cardTheme: CardThemeData(
      color: AppColors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppColors.border),
      ),
    ),
    dividerTheme: const DividerThemeData(color: AppColors.border, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surface,
      border: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: AppColors.primary, width: 2),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.surface,
      shape: shape,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: AppColors.surface,
      side: const BorderSide(color: AppColors.border),
      shape: const StadiumBorder(side: BorderSide(color: AppColors.border)),
      labelStyle: const TextStyle(color: AppColors.text),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppColors.surface,
      indicatorColor: AppColors.primarySoft,
      indicatorShape: const StadiumBorder(),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 11,
          color: AppColors.text,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.onPrimary,
        minimumSize: minSize,
        shape: shape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.primary,
        side: const BorderSide(color: AppColors.primary),
        minimumSize: minSize,
        shape: shape,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.primary,
        minimumSize: minSize,
        shape: shape,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? AppColors.primary
            : AppColors.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? AppColors.primary.withValues(alpha: 0.35)
            : AppColors.border,
      ),
    ),
  );
}

class AttendApp extends StatefulWidget {
  const AttendApp({super.key});
  @override
  State<AttendApp> createState() => _AttendAppState();
}

class _AttendAppState extends State<AttendApp> with WidgetsBindingObserver {
  late final NotificationService notifications = NotificationService();
  late final AppUpdateService updateService = AppUpdateService();
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late final AppController app;
  bool _updateAvailable = false;
  bool _noticeShowing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    app = AppController(LocalStore());
    app.addListener(_onAppChanged);
    app.initialize();
    _checkForUpdate();
  }

  Future<void> _checkForUpdate() async {
    final available = await updateService.checkForUpdate();
    if (mounted && available != _updateAvailable) {
      setState(() => _updateAvailable = available);
    }
  }

  void _onAppChanged() {
    if (!app.loading && app.loadFailure == null) {
      notifications.sync(app);
      // Keeps the home screen widget in step with every change in the app.
      HomeWidgetService.sync(app);
    }
    _scheduleUpdateNotice();
  }

  void _scheduleUpdateNotice() {
    if (_noticeShowing || app.loading || app.loadFailure != null) return;
    if (app.updateNotice == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || _noticeShowing) return;
      final notice = app.updateNotice;
      final navigatorContext = _navigatorKey.currentContext;
      if (notice == null || navigatorContext == null) return;
      _noticeShowing = true;
      try {
        await _showUpdateNoticeDialog(navigatorContext, notice);
      } finally {
        _noticeShowing = false;
      }
    });
  }

  Future<void> _backUpAndShare(String name, String subject) async {
    final result = await app.backUpNow();
    if (!mounted) return;
    await shareJsonText(
      context,
      app.exportBackupJson(),
      name: name,
      subject: subject,
    );
    if (!mounted) return;
    final backup = app.backupService;
    showBackupMessage(
      context,
      result != null
          ? 'Backup saved to ${backup?.locationLabel ?? result.location}'
          : backup?.lastBackupError != null
          ? 'Backup failed: ${backup!.lastBackupError}'
          : 'Backup folder is not available on this platform',
      error: result == null,
    );
  }

  Future<void> _showUpdateNoticeDialog(
    BuildContext context,
    UpdateNotice notice,
  ) async {
    final backup = app.backupService;
    final where = notice.backupLocation ?? backup?.locationLabel;
    final action = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Summit was updated'),
        content: Text(
          'Updated from ${notice.fromVersion} to ${notice.toVersion}.\n\n'
          '${notice.backupSaved ? 'A backup of your previous data was saved before anything changed.' : 'No file backup could be written before this update. Your previous data is still kept in Summit\'s recovery storage.'}'
          '${notice.backupSaved && notice.backupFile != null ? '\n\nFile: ${notice.backupFile}${where != null && where.isNotEmpty ? '\nFolder: $where' : ''}' : ''}\n\n'
          'You can also save a copy somewhere else now.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'later'),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'backup'),
            child: const Text('Back up now'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    await app.dismissUpdateNotice();
    if (action == 'backup' && mounted) {
      final name = backup?.manualFileName() ?? 'summit-backup.json';
      await _backUpAndShare(name, 'Summit backup');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      // Make sure queued backup writes finish before the process can sleep.
      app.backupService?.flush();
    }
    // A widget tap may have changed storage while the app was in the
    // background, so reload when the app comes back.
    if (state == AppLifecycleState.resumed) app.reload();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    app.removeListener(_onAppChanged);
    app.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConfig.appName,
      navigatorKey: _navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: AnimatedBuilder(
        animation: app,
        builder: (context, _) {
          if (app.loading) {
            return const Scaffold(body: Center(child: AppLogo(size: 96)));
          }
          if (app.loadFailure != null) {
            return StorageRecoveryScreen(app: app);
          }
          return Column(
            children: [
              if (_updateAvailable)
                _UpdateAvailableBanner(
                  onBackUp: () {
                    final name =
                        app.backupService?.manualFileName() ??
                        'summit-backup.json';
                    _backUpAndShare(name, 'Summit backup before update');
                  },
                  onUpdate: () => updateService.startUpdate(),
                  onDismiss: () => setState(() => _updateAvailable = false),
                ),
              Expanded(
                child: _MainShell(app: app, notifications: notifications),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _UpdateAvailableBanner extends StatelessWidget {
  const _UpdateAvailableBanner({
    required this.onBackUp,
    required this.onUpdate,
    required this.onDismiss,
  });
  final VoidCallback onBackUp;
  final VoidCallback onUpdate;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.primarySoft,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.system_update_alt,
                    size: 20,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'New version available — back up before updating',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: AppColors.text,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: onDismiss,
                    tooltip: 'Later',
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: onBackUp,
                    child: const Text('Back up now'),
                  ),
                  FilledButton(
                    onPressed: onUpdate,
                    child: const Text('Update'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MainShell extends StatefulWidget {
  const _MainShell({required this.app, required this.notifications});
  final AppController app;
  final NotificationService notifications;
  @override
  State<_MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<_MainShell> {
  int selected = 0;
  @override
  Widget build(BuildContext context) {
    final pages = [
      HomeScreen(app: widget.app),
      TimetableScreen(app: widget.app),
      CalendarScreen(app: widget.app),
      ManageScreen(app: widget.app, notifications: widget.notifications),
    ];
    return Scaffold(
      body: SafeArea(
        child: IndexedStack(index: selected, children: pages),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected,
        onDestinationSelected: (v) => setState(() => selected = v),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.calendar_view_week_outlined),
            selectedIcon: Icon(Icons.calendar_view_week),
            label: 'Timetable',
          ),
          NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month),
            label: 'Calendar',
          ),
          NavigationDestination(
            icon: Icon(Icons.tune_outlined),
            selectedIcon: Icon(Icons.tune),
            label: 'Manage',
          ),
        ],
      ),
    );
  }
}
