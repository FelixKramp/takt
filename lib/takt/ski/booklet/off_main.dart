// Feature 22 – schwere Arbeit neben dem UI-Thread.
import 'dart:isolate';

import 'package:flutter/foundation.dart';

/// In Tests abschaltbar, damit nichts auf ein Isolate warten muss.
@visibleForTesting
bool bookletIsolates = true;

/// [work] darf nur Werte einfangen, die sich an ein Isolate schicken lassen.
Future<T> offMain<T>(T Function() work) async =>
    bookletIsolates ? Isolate.run(work) : work();
