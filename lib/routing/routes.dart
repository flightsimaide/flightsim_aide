/// Route paths for the app's go_router table.
abstract final class Routes {
  /// Home screen.
  static const home = '/';

  /// The manufacturers of an aircraft category, under Home.
  static const category = '/hangar/:category';

  /// The aircraft of one manufacturer in a category.
  static const manufacturer = '/hangar/:category/:manufacturer';

  /// The aircraft of one manufacturer, whatever their category.
  static const maker = '/maker/:manufacturer';

  /// Concrete location for every aircraft [manufacturer] makes.
  static String makerPath(String manufacturer) =>
      '/maker/${Uri.encodeComponent(manufacturer)}';

  /// Concrete location for the category called [name].
  static String categoryPath(String name) => '/hangar/$name';

  /// Concrete location for [manufacturer] in the category called [category].
  static String manufacturerPath(String category, String manufacturer) =>
      '/hangar/$category/${Uri.encodeComponent(manufacturer)}';

  /// The in-app browser that gets checklists.
  static const getChecklists = '/get-checklists';

  /// The installed checklists as folders, to rename, move and remove.
  static const editChecklists = '/edit-checklists';

  /// Checklist list screen.
  static const list = '/checklists';

  /// Connection screen.
  static const connection = '/connection';

  /// Settings screen.
  static const settings = '/settings';

  /// Appearance screen, under Settings.
  static const appearance = '/settings/appearance';

  /// Voice screen, under Settings.
  static const voice = '/settings/voice';

  /// The manufacturers of each category.
  static const manufacturers = '/settings/manufacturers';

  /// Checklists screen (undo on untick), under Settings.
  static const checklistSettings = '/settings/checklists';

  /// Checklist detail route pattern; the `:name` segment is URL-encoded.
  static const detail = '/checklists/:name';

  /// Concrete detail location for the checklist called [name].
  static String detailPath(String name) =>
      '/checklists/${Uri.encodeComponent(name)}';
}
