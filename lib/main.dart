import 'package:flutter/widgets.dart';

import 'app.dart';
import 'storage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(AmatlApp(dir: await notesDir()));
}
