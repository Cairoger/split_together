import 'package:flutter/services.dart';

const _shareChannel = MethodChannel('split_together/meal_share');

Future<void> shareMealText(String text) =>
    _shareChannel.invokeMethod<void>('shareText', text);

Future<void> shareMealImage(Uint8List png) =>
    _shareChannel.invokeMethod<void>('shareImage', png);
