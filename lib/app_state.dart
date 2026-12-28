import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum LibraryView {
  list('List', Icons.view_agenda_outlined),
  grid('Grid', Icons.grid_view_outlined),
  details('Details', Icons.view_headline);

  const LibraryView(this.label, this.icon);
  final String label;
  final IconData icon;
}

enum LibrarySort {
  newest('Newest first'),
  oldest('Oldest first'),
  name('Name');

  const LibrarySort(this.label);
  final String label;
}

/// Remembered preferences observed from more than one place.
class AppState extends ChangeNotifier {
  ThemeMode _themeMode = ThemeMode.system;
  LibraryView _view = LibraryView.list;
  LibrarySort _sort = LibrarySort.newest;
  bool _groupByTag = false;
  bool _cleanPages = true;

  ThemeMode get themeMode => _themeMode;
  LibraryView get view => _view;
  LibrarySort get sort => _sort;
  bool get groupByTag => _groupByTag;

  /// Whiten paper and remove shadows on new document scans.
  bool get cleanPages => _cleanPages;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _themeMode = ThemeMode.values.asNameMap()[prefs.getString('theme_mode')] ?? _themeMode;
    _view = LibraryView.values.asNameMap()[prefs.getString('library_view')] ?? _view;
    _sort = LibrarySort.values.asNameMap()[prefs.getString('library_sort')] ?? _sort;
    _groupByTag = prefs.getBool('library_group') ?? _groupByTag;
    _cleanPages = prefs.getBool('clean_pages') ?? _cleanPages;
    notifyListeners();
  }

  Future<void> _save(String key, String value) async {
    notifyListeners();
    await (await SharedPreferences.getInstance()).setString(key, value);
  }

  Future<void> setThemeMode(ThemeMode mode) {
    _themeMode = mode;
    return _save('theme_mode', mode.name);
  }

  Future<void> setView(LibraryView view) {
    _view = view;
    return _save('library_view', view.name);
  }

  Future<void> setSort(LibrarySort sort) {
    _sort = sort;
    return _save('library_sort', sort.name);
  }

  Future<void> setGroupByTag(bool value) async {
    _groupByTag = value;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setBool('library_group', value);
  }

  Future<void> setCleanPages(bool value) async {
    _cleanPages = value;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setBool('clean_pages', value);
  }
}
