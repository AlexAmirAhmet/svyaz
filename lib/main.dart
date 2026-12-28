import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'home_page.dart';
import 'l10n.dart';
import 'metrics.dart';
import 'model.dart';
import 'platform.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  var broken = false;
  AppData? data;
  try {
    final text = await Phone.load();
    if (text != null) data = AppData.decode(text);
  } catch (_) {
    broken = true;
  }
  if (data == null) {
    final code = WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    data = AppData()..lang = languages.containsKey(code) ? code : 'ru';
  }
  runApp(SvyazApp(data: data, broken: broken));
}

class SvyazApp extends StatelessWidget {
  const SvyazApp({super.key, required this.data, this.broken = false});

  final AppData data;
  final bool broken;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: AppColors.back,
          systemNavigationBarIconBrightness: Brightness.light,
        ),
        child: MaterialApp(
          title: 'Связь',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            brightness: Brightness.dark,
            scaffoldBackgroundColor: AppColors.back,
            colorScheme: const ColorScheme.dark(primary: AppColors.blue, surface: AppColors.back, onSurface: AppColors.text),
          ),
          builder: (context, child) => MediaQuery.withClampedTextScaling(maxScaleFactor: 1.15, child: child!),
          home: HomePage(data: data, broken: broken),
        ),
      );
}
