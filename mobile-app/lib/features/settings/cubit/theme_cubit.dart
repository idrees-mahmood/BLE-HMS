import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppThemeMode { system, light, dark }

class ThemeCubit extends Cubit<AppThemeMode> {
  static const _key = 'theme_mode';

  ThemeCubit() : super(AppThemeMode.system);

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_key);
    if (stored != null) {
      emit(
        AppThemeMode.values.firstWhere(
          (mode) => mode.name == stored,
          orElse: () => AppThemeMode.system,
        ),
      );
    }
  }

  Future<void> cycle() async {
    final next =
        AppThemeMode.values[(state.index + 1) % AppThemeMode.values.length];
    emit(next);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, next.name);
  }

  ThemeMode get flutterThemeMode => switch (state) {
        AppThemeMode.system => ThemeMode.system,
        AppThemeMode.light => ThemeMode.light,
        AppThemeMode.dark => ThemeMode.dark,
      };
}