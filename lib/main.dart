import 'package:flutter/widgets.dart';

import 'app/bootstrap.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // The splash paints on the first frame; storage and the audio engine start
  // up behind it (see startPlaySir).
  runApp(const AppBootstrap());
}
