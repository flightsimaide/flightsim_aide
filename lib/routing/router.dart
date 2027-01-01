import 'package:go_router/go_router.dart';

import '../domain/models/library/aircraft_category.dart';
import '../ui/checklist_detail/widgets/checklist_detail_screen.dart';
import '../ui/checklist_list/widgets/checklist_list_screen.dart';
import '../ui/connection/widgets/connection_screen.dart';
import '../ui/edit_checklists/widgets/edit_checklists_screen.dart';
import '../ui/get_checklists/widgets/get_checklists_screen.dart';
import '../ui/home/widgets/hangar_browse_screen.dart';
import '../ui/home/widgets/home_screen.dart';
import '../ui/settings/widgets/appearance_screen.dart';
import '../ui/settings/widgets/checklist_settings_screen.dart';
import '../ui/settings/widgets/manufacturers_screen.dart';
import '../ui/settings/widgets/settings_screen.dart';
import '../ui/settings/widgets/voice_settings_screen.dart';
import 'app_shell.dart';
import 'routes.dart';

AircraftCategory _category(String? name) =>
    AircraftCategory.values.asNameMap()[name] ?? AircraftCategory.other;

/// Builds the app's router, starting at [initialLocation].
///
/// The screens are built from the repositories provided above the router.
GoRouter createRouter({String initialLocation = Routes.home}) {
  return GoRouter(
    initialLocation: initialLocation,
    routes: [
      // Outside the shell: the page needs the whole screen.
      GoRoute(
        path: Routes.getChecklists,
        builder: (context, state) => const GetChecklistsScreen(),
      ),
      ShellRoute(
        builder: (context, state, child) =>
            AppShell(location: state.uri.path, child: child),
        routes: [
          GoRoute(
            path: Routes.home,
            builder: (context, state) => const HomeScreen(),
          ),
          GoRoute(
            path: Routes.maker,
            builder: (context, state) => HangarBrowseScreen(
              manufacturer: state.pathParameters['manufacturer'],
            ),
          ),
          GoRoute(
            path: Routes.category,
            builder: (context, state) => HangarBrowseScreen(
              category: _category(state.pathParameters['category']),
            ),
          ),
          GoRoute(
            path: Routes.manufacturer,
            builder: (context, state) => HangarBrowseScreen(
              category: _category(state.pathParameters['category']),
              manufacturer: state.pathParameters['manufacturer'],
            ),
          ),
          GoRoute(
            path: Routes.editChecklists,
            builder: (context, state) => const EditChecklistsScreen(),
          ),
          GoRoute(
            path: Routes.list,
            builder: (context, state) => const ChecklistListScreen(),
          ),
          GoRoute(
            path: Routes.connection,
            builder: (context, state) => const ConnectionScreen(),
          ),
          GoRoute(
            path: Routes.settings,
            builder: (context, state) => const SettingsScreen(),
          ),
          GoRoute(
            path: Routes.appearance,
            builder: (context, state) => const AppearanceScreen(),
          ),
          GoRoute(
            path: Routes.checklistSettings,
            builder: (context, state) => const ChecklistSettingsScreen(),
          ),
          GoRoute(
            path: Routes.manufacturers,
            builder: (context, state) => const ManufacturersScreen(),
          ),
          GoRoute(
            path: Routes.voice,
            builder: (context, state) => const VoiceSettingsScreen(),
          ),
          GoRoute(
            path: Routes.detail,
            builder: (context, state) => ChecklistDetailScreen(
              checklistName: state.pathParameters['name']!,
            ),
          ),
        ],
      ),
    ],
  );
}
