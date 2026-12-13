import 'package:material_ui/material_ui.dart';

import 'config/app_config.dart';
import 'data/local_store.dart';
import 'screens/calendar_screen.dart';
import 'screens/home_screen.dart';
import 'screens/manage_screen.dart';
import 'screens/timetable_screen.dart';
import 'state/app_controller.dart';
import 'services/notification_service.dart';

void main() => runApp(const AttendApp());

class AttendApp extends StatefulWidget {
  const AttendApp({super.key});
  @override
  State<AttendApp> createState() => _AttendAppState();
}

class _AttendAppState extends State<AttendApp> {
  late final NotificationService notifications = NotificationService();
  late final AppController app;
  @override
  void initState() {
    super.initState();
    app = AppController(LocalStore());
    app.addListener(_syncNotifications);
    app.initialize();
  }

  void _syncNotifications() {
    notifications.sync(app);
  }

  @override
  void dispose() {
    app.removeListener(_syncNotifications);
    app.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      brightness: Brightness.light,
      surface: AppColors.surface,
    );

    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );
    const minSize = Size(0, 50);

    return MaterialApp(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: AppColors.background,
        appBarTheme: const AppBarTheme(
          backgroundColor: AppColors.background,
          foregroundColor: AppColors.text,
          elevation: 0,
        ),
        cardTheme: CardThemeData(
          color: AppColors.surface,
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(17),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: AppColors.background,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: AppColors.surface,
          indicatorColor: AppColors.primarySoft,
          labelTextStyle: WidgetStateProperty.resolveWith(
            (states) => TextStyle(
              fontSize: 11,
              fontWeight: states.contains(WidgetState.selected)
                  ? FontWeight.w700
                  : FontWeight.w500,
            ),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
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
      ),
      home: AnimatedBuilder(
        animation: app,
        builder: (context, _) => app.loading
            ? const Scaffold(
                body: Center(
                  child: CircularProgressIndicator(color: AppColors.primary),
                ),
              )
            : _MainShell(app: app, notifications: notifications),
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
