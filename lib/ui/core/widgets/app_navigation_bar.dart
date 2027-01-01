import 'package:flutter/material.dart';

/// The bottom bar of every page: Home, Checklists and Settings. The app shell
/// shows it under every routed page.
class AppNavigationBar extends StatelessWidget {
  /// Creates the bar.
  const AppNavigationBar({
    required this.selectedIndex,
    required this.checklistsEnabled,
    required this.onHome,
    required this.onChecklists,
    required this.onSettings,
    super.key,
  });

  /// The entry of the page on screen: 0 Home, 1 Checklists, 2 Settings.
  final int selectedIndex;

  /// Whether a checklist is loaded, so the Checklists page has something to
  /// show.
  final bool checklistsEnabled;

  /// Called when Home is tapped.
  final VoidCallback onHome;

  /// Called when Checklists is tapped.
  final VoidCallback onChecklists;

  /// Called when Settings is tapped.
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    return NavigationBar(
      selectedIndex: selectedIndex,
      onDestinationSelected: (index) {
        switch (index) {
          case 0:
            onHome();
          case 1:
            onChecklists();
          case 2:
            onSettings();
        }
      },
      destinations: [
        const NavigationDestination(
          icon: Icon(Icons.home_outlined),
          selectedIcon: Icon(Icons.home),
          label: 'Home',
        ),
        NavigationDestination(
          enabled: checklistsEnabled,
          icon: const Icon(Icons.checklist),
          label: 'Checklists',
        ),
        const NavigationDestination(
          icon: Icon(Icons.settings_outlined),
          selectedIcon: Icon(Icons.settings),
          label: 'Settings',
        ),
      ],
    );
  }
}
