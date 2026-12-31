import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../data/repositories/checklist/checklist_progress_repository.dart';
import '../data/repositories/checklist/checklist_repository.dart';
import '../data/repositories/flight_sim/flight_sim_repository.dart';
import '../data/repositories/library/checklist_library_repository.dart';
import '../data/repositories/settings/settings_repository.dart';
import '../ui/connection/cubit/connection_cubit.dart';
import '../ui/connection/cubit/connection_dialog_cubit.dart';
import '../ui/connection/cubit/connection_notice_cubit.dart';
import '../ui/connection/cubit/sim_only_cubit.dart';
import '../ui/connection/widgets/connection_dialog_host.dart';
import '../ui/connection/widgets/connection_notices.dart';
import '../ui/connection/widgets/save_manual_ip_prompt.dart';
import '../ui/connection/widgets/sim_only_host.dart';
import '../ui/core/widgets/app_navigation_bar.dart';
import '../ui/home/cubit/hangar_cubit.dart';
import '../ui/home/cubit/home_cubit.dart';
import '../ui/home/cubit/home_state.dart';
import '../ui/home/cubit/install_cubit.dart';
import '../ui/home/widgets/install_host.dart';
import '../utils/app_exception.dart';
import 'routes.dart';

T? _optional<T>(BuildContext context) {
  try {
    return context.read<T>();
  } on ProviderNotFoundException {
    return null;
  }
}

/// Wraps every routed screen: creates the app-wide cubits once and shows the
/// connection notices around the screen. Without a [FlightSimRepository] (the
/// file and sample sources) there is no connection cubit and no notice.
class AppShell extends StatelessWidget {
  /// Creates the shell around the routed [child], which is at [location].
  const AppShell({required this.child, this.location = Routes.home, super.key});

  /// The current screen.
  final Widget child;

  /// The path of the current screen, to mark its entry in the bottom bar.
  final String location;

  @override
  Widget build(BuildContext context) {
    final sim = _optional<FlightSimRepository>(context);
    final settings = _optional<SettingsRepository>(context);
    final connected = sim != null && settings != null;
    final library = _optional<ChecklistLibraryRepository>(context);
    final installs = connected && library != null;
    return MultiBlocProvider(
      providers: [
        BlocProvider<HomeCubit>(
          create: (context) => HomeCubit(
            checklistRepository: context.read<ChecklistRepository>(),
            progressRepository: context.read<ChecklistProgressRepository>(),
            flightSim: sim,
            library: library,
            onInstallNeeded: installs
                ? () => context.read<InstallCubit>().start()
                : null,
          ),
        ),
        if (installs)
          BlocProvider<InstallCubit>(
            lazy: false,
            create: (context) {
              final home = context.read<HomeCubit>();
              return InstallCubit(
                library: library,
                flightSim: sim,
                onInstalled: (entry) => unawaited(home.openEntry(entry)),
                // With another aircraft's checklist open, the aircraft
                // changed dialog asks instead.
                mayAsk: (aircraft) => switch (home.state) {
                  HomeLoaded(followsSim: true, aircraft: final loaded?) =>
                    loaded.aircraftPath == aircraft.aircraftPath,
                  _ => true,
                },
              );
            },
          ),
        BlocProvider<HangarCubit>(
          create: (context) => HangarCubit(
            checklists: context.read<ChecklistRepository>(),
            progress: context.read<ChecklistProgressRepository>(),
            library: library,
          ),
        ),
        if (connected)
          BlocProvider<ConnectionCubit>(
            create: (_) => ConnectionCubit(flightSim: sim, settings: settings),
          ),
        if (connected)
          BlocProvider<ConnectionDialogCubit>(
            lazy: false,
            create: (context) => ConnectionDialogCubit(
              connection: context.read<ConnectionCubit>(),
            ),
          ),
        if (connected)
          BlocProvider<SimOnlyCubit>(
            lazy: false,
            create: (context) => SimOnlyCubit(flightSim: sim),
          ),
        if (connected)
          BlocProvider<ConnectionNoticeCubit>(
            lazy: false,
            create: (context) => ConnectionNoticeCubit(
              connection: context.read<ConnectionCubit>(),
            ),
          ),
      ],
      child: _ShellEffects(
        child: _WithNavigationBar(
          location: location,
          child: connected
              ? BlocListener<HomeCubit, HomeState>(
                  listenWhen: (_, current) =>
                      current is HomeLoaded || current is HomePromptRestore,
                  listener: (context, state) {
                    context.read<ConnectionCubit>().setLoadedAircraft(
                      switch (state) {
                        // A checklist opened by hand is not what the
                        // simulator was followed to.
                        HomeLoaded(followsSim: false) => null,
                        HomeLoaded(:final aircraft) => aircraft,
                        HomePromptRestore(:final aircraft) => aircraft,
                        _ => null,
                      },
                    );
                  },
                  child: ConnectionNotices(
                    child: ConnectionDialogHost(
                      child: SimOnlyHost(
                        child: installs
                            ? InstallHost(
                                child: SaveManualIpPrompt(child: child),
                              )
                            : SaveManualIpPrompt(child: child),
                      ),
                    ),
                  ),
                )
              : child,
        ),
      ),
    );
  }
}

/// Puts the bottom navigation bar under every routed page.
class _WithNavigationBar extends StatefulWidget {
  const _WithNavigationBar({required this.location, required this.child});

  final String location;
  final Widget child;

  @override
  State<_WithNavigationBar> createState() => _WithNavigationBarState();
}

class _WithNavigationBarState extends State<_WithNavigationBar> {
  @override
  void didUpdateWidget(_WithNavigationBar old) {
    super.didUpdateWidget(old);
    // Opening a checklist announces nothing, so the home page asks again
    // when it comes back into view.
    if (old.location != widget.location && widget.location == Routes.home) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.read<HangarCubit>().refresh();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final location = widget.location;
    final child = widget.child;
    final onList = location.startsWith(Routes.list);
    final onSettings = location.startsWith(Routes.settings);
    return Scaffold(
      body: child,
      bottomNavigationBar: BlocBuilder<HomeCubit, HomeState>(
        builder: (context, _) => AppNavigationBar(
          selectedIndex: onSettings ? 2 : (onList ? 1 : 0),
          checklistsEnabled:
              context.read<ChecklistRepository>().current != null,
          onHome: () => context.go(Routes.home),
          onSettings: () {
            if (!onSettings) {
              context.push(Routes.settings);
            } else if (location != Routes.settings) {
              // On Appearance: back to the Settings list.
              if (context.canPop()) {
                context.pop();
              } else {
                context.go(Routes.settings);
              }
            }
          },
          onChecklists: () {
            if (!onList) {
              context.push(Routes.list);
            } else if (location != Routes.list) {
              // On a checklist's page: back to the list.
              if (context.canPop()) {
                context.pop();
              } else {
                context.go(Routes.list);
              }
            }
          },
        ),
      ),
    );
  }
}

/// App-wide reactions: the background/foreground cycle and failed saves.
class _ShellEffects extends StatefulWidget {
  const _ShellEffects({required this.child});

  final Widget child;

  @override
  State<_ShellEffects> createState() => _ShellEffectsState();
}

class _ShellEffectsState extends State<_ShellEffects>
    with WidgetsBindingObserver {
  StreamSubscription<AppException>? _errors;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _errors ??= context
        .read<ChecklistProgressRepository>()
        .persistenceErrors
        .listen(_onSaveError);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _errors?.cancel();
    super.dispose();
  }

  void _onSaveError(AppException error) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Could not save your progress on this device.'),
        ),
      );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final home = context.read<HomeCubit>();
    final connection = _connection();
    switch (state) {
      case AppLifecycleState.paused:
        home.appPaused();
        connection?.pauseLink();
      case AppLifecycleState.resumed:
        connection?.resumeLink();
        home.appResumed();
      default:
        break;
    }
  }

  ConnectionCubit? _connection() {
    try {
      return context.read<ConnectionCubit>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
