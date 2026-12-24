import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../config/app_constants.dart';
import '../../state/app_controller.dart';
import '../../state/garage_state.dart';
import '../screens/costs_backup_screen.dart';
import '../screens/fuel_screen.dart';
import '../screens/history_screen.dart';
import '../screens/onboarding_wizard_screen.dart';
import '../screens/plan_screen.dart';
import '../screens/status_screen.dart';
import '../screens/vehicle_vault_screen.dart';
import '../widgets/preferences_sheet.dart';
import '../widgets/vehicle_profile_sheet.dart';

/// Responsive primary navigation shell switching between `NavigationBar`
/// (`< 840dp`) and `NavigationRail` (`>= 840dp`), mounting ONLY the active tab
/// so every contractual `Key` resolves uniquely to `findsOneWidget`.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  static const double _desktopBreakpoint = 840.0;
  static const double _extendedRailBreakpoint = 1100.0;

  int _selectedIndex = 0;
  String? _historyPlanItemFilterId;
  bool _wasInOnboarding = false;
  String? _lastScheduledStatusMessage;

  void _maybeShowStatusSnackBar(AppController controller, GarageState state) {
    final String? message = state.statusMessage;
    if (message == null || message.isEmpty) {
      _lastScheduledStatusMessage = null;
      return;
    }
    if (_lastScheduledStatusMessage == message) {
      return;
    }
    _lastScheduledStatusMessage = message;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
      controller.clearStatusMessage();
    });
  }

  void _openHistoryForPlanItem(String planItemId) {
    setState(() {
      _historyPlanItemFilterId = planItemId;
      _selectedIndex = 2;
    });
  }

  Widget _buildActiveTab(AppController controller, GarageState state) {
    return switch (_selectedIndex) {
      0 => StatusScreen(controller: controller, state: state),
      1 => FuelScreen(controller: controller, state: state),
      2 => HistoryScreen(
        key: ValueKey<String>(
          'history_tab_${_historyPlanItemFilterId ?? 'all'}',
        ),
        controller: controller,
        state: state,
        initialPlanItemFilterId: _historyPlanItemFilterId,
      ),
      3 => PlanScreen(
        controller: controller,
        state: state,
        onOpenHistoryForPlanItem: _openHistoryForPlanItem,
      ),
      _ => CostsBackupScreen(controller: controller, state: state),
    };
  }

  @override
  Widget build(BuildContext context) {
    final AppController controller = context.watch<AppController>();
    final GarageState state = controller.state;

    _maybeShowStatusSnackBar(controller, state);

    if (state.isLoading && state.vehicle == null) {
      return Scaffold(
        appBar: AppBar(title: const Text(AppConstants.appShortTitle)),
        body: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              CircularProgressIndicator(),
              SizedBox(height: 12),
              Text('Cargando tu vehículo...'),
            ],
          ),
        ),
      );
    }

    if (state.needsOnboarding) {
      _wasInOnboarding = true;
      return OnboardingWizardScreen(controller: controller);
    }
    if (_wasInOnboarding) {
      _wasInOnboarding = false;
      _selectedIndex = 0;
    }

    final bool showLoadErrorView =
        !state.isLoading && !state.hasLoadedSnapshot && state.vehicle == null;
    final Widget bodyContent = showLoadErrorView
        ? _WorkspaceLoadErrorView(
            isSyncing: state.isSyncing,
            onRetry: controller.retryWorkspace,
          )
        : _buildActiveTab(controller, state);

    final double width = MediaQuery.sizeOf(context).width;
    final bool isWide = width >= _desktopBreakpoint;
    final bool extendedRail = width >= _extendedRailBreakpoint;

    final Widget mainContent = Column(
      children: <Widget>[
        if (state.isSyncing) const LinearProgressIndicator(minHeight: 2),
        if (state.isPreviewMode)
          _PreviewModeBanner(
            isSyncing: state.isSyncing,
            onSignIn: controller.signInWithGoogle,
          ),
        if (state.hasError)
          _ErrorBanner(
            message: state.errorMessage!,
            onDismiss: controller.clearError,
          ),
        Expanded(
          child: isWide
              ? Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 960),
                    child: bodyContent,
                  ),
                )
              : bodyContent,
        ),
      ],
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text(AppConstants.appShortTitle),
        actions: <Widget>[
          if (state.vehicle != null)
            IconButton(
              key: const Key('btn_open_vault_appbar'),
              tooltip: 'Bóveda rápida offline',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => VehicleVaultScreen(controller: controller),
                ),
              ),
              icon: const Icon(Icons.shield_outlined),
            ),
          if (state.vehicle != null)
            IconButton(
              key: const Key('btn_open_vehicle_profile'),
              tooltip: 'Perfil del vehículo',
              onPressed: () =>
                  showVehicleProfileSheet(context, controller: controller),
              icon: const Icon(Icons.directions_car_outlined),
            ),
          IconButton(
            key: const Key('btn_open_preferences'),
            tooltip: 'Preferencias y alertas',
            onPressed: () =>
                showPreferencesSheet(context, controller: controller),
            icon: const Icon(Icons.tune_outlined),
          ),
          if (state.isAuthenticated)
            IconButton(
              key: const Key('btn_sign_out'),
              tooltip: 'Cerrar sesión',
              onPressed: state.isSyncing ? null : () => controller.signOut(),
              icon: const Icon(Icons.logout),
            ),
        ],
      ),
      body: isWide
          ? Row(
              children: <Widget>[
                NavigationRail(
                  selectedIndex: _selectedIndex,
                  extended: extendedRail,
                  labelType: extendedRail
                      ? NavigationRailLabelType.none
                      : NavigationRailLabelType.all,
                  onDestinationSelected: (int index) {
                    setState(() {
                      if (index != 2) _historyPlanItemFilterId = null;
                      _selectedIndex = index;
                    });
                  },
                  destinations: <NavigationRailDestination>[
                    _railDestination(
                      key: const Key('nav_tab_status'),
                      icon: Icons.dashboard_outlined,
                      selectedIcon: Icons.dashboard,
                      label: 'Estado',
                      extended: extendedRail,
                    ),
                    _railDestination(
                      key: const Key('nav_tab_fuel'),
                      icon: Icons.local_gas_station_outlined,
                      selectedIcon: Icons.local_gas_station,
                      label: 'Tanqueo',
                      extended: extendedRail,
                    ),
                    _railDestination(
                      key: const Key('nav_tab_history'),
                      icon: Icons.history_outlined,
                      selectedIcon: Icons.history,
                      label: 'Historial',
                      extended: extendedRail,
                    ),
                    _railDestination(
                      key: const Key('nav_tab_plan'),
                      icon: Icons.build_circle_outlined,
                      selectedIcon: Icons.build_circle,
                      label: 'Plan',
                      extended: extendedRail,
                    ),
                    _railDestination(
                      key: const Key('nav_tab_costs'),
                      icon: Icons.analytics_outlined,
                      selectedIcon: Icons.analytics,
                      label: 'Costos',
                      extended: extendedRail,
                    ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: mainContent),
              ],
            )
          : mainContent,
      bottomNavigationBar: isWide
          ? null
          : NavigationBar(
              selectedIndex: _selectedIndex,
              onDestinationSelected: (int index) {
                setState(() {
                  if (index != 2) _historyPlanItemFilterId = null;
                  _selectedIndex = index;
                });
              },
              destinations: const <NavigationDestination>[
                NavigationDestination(
                  key: Key('nav_tab_status'),
                  icon: Icon(Icons.dashboard_outlined),
                  selectedIcon: Icon(Icons.dashboard),
                  label: 'Estado',
                ),
                NavigationDestination(
                  key: Key('nav_tab_fuel'),
                  icon: Icon(Icons.local_gas_station_outlined),
                  selectedIcon: Icon(Icons.local_gas_station),
                  label: 'Tanqueo',
                ),
                NavigationDestination(
                  key: Key('nav_tab_history'),
                  icon: Icon(Icons.history_outlined),
                  selectedIcon: Icon(Icons.history),
                  label: 'Historial',
                ),
                NavigationDestination(
                  key: Key('nav_tab_plan'),
                  icon: Icon(Icons.build_circle_outlined),
                  selectedIcon: Icon(Icons.build_circle),
                  label: 'Plan',
                ),
                NavigationDestination(
                  key: Key('nav_tab_costs'),
                  icon: Icon(Icons.analytics_outlined),
                  selectedIcon: Icon(Icons.analytics),
                  label: 'Costos',
                ),
              ],
            ),
    );
  }

  NavigationRailDestination _railDestination({
    required Key key,
    required IconData icon,
    required IconData selectedIcon,
    required String label,
    required bool extended,
  }) {
    return NavigationRailDestination(
      icon: Icon(icon),
      selectedIcon: Icon(selectedIcon),
      label: ConstrainedBox(
        key: key,
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        child: Align(
          alignment: extended
              ? AlignmentDirectional.centerStart
              : Alignment.center,
          widthFactor: 1.0,
          child: Text(label),
        ),
      ),
    );
  }
}

class _PreviewModeBanner extends StatelessWidget {
  const _PreviewModeBanner({
    required this.isSyncing,
    required this.onSignIn,
  });

  final bool isSyncing;
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return Container(
      key: const Key('preview_banner'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(
          alpha: theme.brightness == Brightness.dark ? 0.18 : 0.08,
        ),
        border: Border(
          bottom: BorderSide(color: scheme.primary.withValues(alpha: 0.25)),
        ),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(Icons.visibility_outlined, color: scheme.primary),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    'Vista previa local — Inicia sesión con Google para '
                    'guardar y sincronizar tu historial en la nube.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          FilledButton.tonalIcon(
            key: const Key('btn_google_signin'),
            onPressed: isSyncing ? null : onSignIn,
            icon: const Icon(Icons.login),
            label: const Text('Iniciar sesión con Google'),
          ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({
    required this.message,
    required this.onDismiss,
  });

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return Container(
      key: const Key('error_banner'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: scheme.errorContainer,
      child: Row(
        children: <Widget>[
          Icon(Icons.error_outline, color: scheme.onErrorContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onErrorContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Cerrar aviso',
            onPressed: onDismiss,
            icon: Icon(Icons.close, color: scheme.onErrorContainer),
          ),
        ],
      ),
    );
  }
}

class _WorkspaceLoadErrorView extends StatelessWidget {
  const _WorkspaceLoadErrorView({
    required this.isSyncing,
    required this.onRetry,
  });

  final bool isSyncing;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return Center(
      key: const Key('workspace_load_error_view'),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    Icons.cloud_off_outlined,
                    size: 48,
                    color: scheme.error,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'No pudimos cargar tu vehículo',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Verifica tu conexión a internet e inténtalo nuevamente '
                    'para recuperar tu historial y plan sincronizados.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    key: const Key('btn_retry_workspace'),
                    onPressed: isSyncing ? null : onRetry,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Reintentar'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
