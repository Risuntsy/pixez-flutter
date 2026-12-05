import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:material_ui/material_ui.dart'
    as material_ui
    show ColorScheme, GlobalMaterialLocalizations, ThemeMode;
import 'package:flutter/services.dart';
import 'package:flutter_acrylic/flutter_acrylic.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:pixez/constants.dart';
import 'package:pixez/fluent/page/splash/splash_page.dart';
import 'package:pixez/main.dart';
import 'package:pixez/src/generated/i18n/app_localizations.dart';
import 'package:pixez_win32/pixez_win32.dart';
import 'package:window_manager/window_manager.dart';

WindowEffect? _effect = null;

initFluent(List<String> args) async {
  if (!Constants.isFluent) return;

  // Must add this line.
  await windowManager.ensureInitialized();
  await windowManager.waitUntilReadyToShow(
    WindowOptions(
      titleBarStyle: Platform.isLinux
          ? TitleBarStyle.normal
          : TitleBarStyle.hidden,
      center: true,
      skipTaskbar: false,
      minimumSize: const Size(350, 600),
    ),
    () async {
      if (!Platform.isLinux) {
        await Window.initialize();
      }
      if (Platform.isWindows) {
        Window.hideWindowControls();
      }

      _effect = await getEffect();
      await windowManager.show();
      await windowManager.focus();
    },
  );
}

Future<WindowEffect> getEffect() async {
  switch (Platform.operatingSystem) {
    case "windows":
      if (await Win32.isBuildOrGreater(22523)) {
        return WindowEffect.tabbed;
      } else if (await Win32.isBuildOrGreater(22000)) {
        return WindowEffect.mica;
        // 亚克力效果由于存在一些问题所以先不启用
        // } else if (windows.isBuildOrGreater(17134)) {
        //   effect = WindowEffect.acrylic;
      }
      return WindowEffect.disabled;
    case "linux":
    case "macos":
    default:
      debugPrint('Not Impliment');
      return WindowEffect.disabled;
  }
}

Widget buildFluentUI(BuildContext context) {
  if (!Constants.isFluent) return Container();

  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
      statusBarColor: Colors.transparent,
    ),
  );
  final botToastBuilder = BotToastInit();

  return DynamicColorBuilder(
    builder: (lightDynamic, darkDynamic) {
      return Observer(
        builder: (context) {
          material_ui.ColorScheme lightColorScheme;
          material_ui.ColorScheme darkColorScheme;
          if (userSetting.useDynamicColor &&
              lightDynamic != null &&
              darkDynamic != null) {
            lightColorScheme = lightDynamic.harmonized();
            darkColorScheme = darkDynamic.harmonized();
          } else {
            Color primary = userSetting.seedColor;
            lightColorScheme = material_ui.ColorScheme.fromSeed(
              seedColor: primary,
            );
            darkColorScheme = material_ui.ColorScheme.fromSeed(
              seedColor: primary,
              brightness: Brightness.dark,
            );
          }

          final isDark = switch (userSetting.themeMode) {
            material_ui.ThemeMode.dark => true,
            material_ui.ThemeMode.system =>
              MediaQuery.platformBrightnessOf(context) == Brightness.dark,
            material_ui.ThemeMode.light => false,
          };

          if (_effect != null && !Platform.isLinux) {
            debugPrint("背景特效: $_effect; 暗色主题: $isDark;");
            Window.setEffect(effect: _effect!, dark: isDark);
          }
          final focusTheme = FocusThemeData(
            glowFactor: is10footScreen(context) ? 2.0 : 0.0,
          );

          final useTransparentBackdrop =
              !Platform.isLinux &&
              _effect != null &&
              _effect != WindowEffect.disabled;

          if (userSetting.themeInitState != 1) {
            final loadingTheme = isDark
                ? FluentThemeData.dark()
                : FluentThemeData.light();
            return FluentTheme(
              data: loadingTheme,
              child: ColoredBox(
                color: loadingTheme.micaBackgroundColor,
                child: const Center(child: ProgressRing()),
              ),
            );
          }

          return FluentApp(
            navigatorObservers: [BotToastNavigatorObserver(), routeObserver],
            locale: userSetting.locale,
            home: Builder(
              builder: (context) {
                return AnnotatedRegion<SystemUiOverlayStyle>(
                  value: SystemUiOverlayStyle(
                    systemNavigationBarColor: Colors.transparent,
                    systemNavigationBarDividerColor: Colors.transparent,
                    systemNavigationBarContrastEnforced: false,
                    statusBarColor: Colors.transparent,
                  ),
                  child: SplashPage(),
                );
              },
            ),
            title: 'PixEz',
            builder: (context, child) {
              child = botToastBuilder(context, child);
              if (!useTransparentBackdrop) {
                final fluentTheme = FluentTheme.of(context);
                final backdropColor = userSetting.isAMOLED
                    ? (fluentTheme.brightness == Brightness.dark
                          ? Colors.black
                          : Colors.white)
                    : fluentTheme.micaBackgroundColor;
                child = ColoredBox(color: backdropColor, child: child);
              }
              return Directionality(
                textDirection: TextDirection.ltr,
                child: child,
              );
            },
            themeMode: ThemeMode.values[userSetting.themeMode.index],
            theme: FluentThemeData.light().copyWith(
              visualDensity: VisualDensity.standard,
              accentColor: lightColorScheme.primary.toAccentColor(),
              scaffoldBackgroundColor: userSetting.isAMOLED
                  ? Colors.white
                  : null,
              micaBackgroundColor: useTransparentBackdrop
                  ? Colors.transparent
                  : null,
              cardColor: lightColorScheme.surfaceContainer,
              focusTheme: focusTheme,
              navigationPaneTheme: useTransparentBackdrop
                  ? NavigationPaneThemeData(
                      highlightColor: lightColorScheme.primary,
                      backgroundColor: Colors.transparent,
                    )
                  : null,
            ),
            darkTheme: FluentThemeData.dark().copyWith(
              visualDensity: VisualDensity.standard,
              accentColor: darkColorScheme.primary.toAccentColor(),
              scaffoldBackgroundColor: userSetting.isAMOLED
                  ? Colors.black
                  : null,
              micaBackgroundColor: useTransparentBackdrop
                  ? Colors.transparent
                  : null,
              cardColor: darkColorScheme.surfaceContainer,
              focusTheme: focusTheme,
              navigationPaneTheme: useTransparentBackdrop
                  ? NavigationPaneThemeData(
                      highlightColor: darkColorScheme.primary,
                      backgroundColor: Colors.transparent,
                    )
                  : null,
            ),
            localizationsDelegates: [
              _FluentLocalizationsDelegate(),
              AppLocalizations.delegate,
              ...material_ui.GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
          );
        },
      );
    },
  );
}

class _FluentLocalizationsDelegate
    extends LocalizationsDelegate<FluentLocalizations> {
  const _FluentLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) {
    return AppLocalizations.supportedLocales.contains(locale);
  }

  @override
  Future<FluentLocalizations> load(Locale locale) {
    return FluentLocalizations.delegate.load(locale);
  }

  @override
  bool shouldReload(covariant LocalizationsDelegate<FluentLocalizations> old) {
    return false;
  }
}
