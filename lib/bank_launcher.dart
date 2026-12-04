import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'bank_apps.dart';
import 'domain.dart';

abstract final class BankLauncher {
  static const _channel = MethodChannel('split_together/bank_launcher');

  static bool supportsDirectOpen(BankAppChoice choice) {
    if (kIsWeb) return false;
    final id = choice.id;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => knownBank(id) != null,
      TargetPlatform.iOS =>
        id == 'com.chinatrust.mobilebank' ||
            id == 'tw.com.taishinbank.mobile' ||
            id.startsWith('ios-shortcut:'),
      _ => false,
    };
  }

  static bool get android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static bool get ios => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static Future<void> copyTransferInfo(String text) async {
    if (android) {
      await _channel.invokeMethod<void>('copyTransferInfo', text);
    } else {
      await Clipboard.setData(ClipboardData(text: text));
    }
  }

  static Future<bool> open(BankAppChoice choice) async {
    if (!supportsDirectOpen(choice)) return false;
    return await _channel.invokeMethod<bool>('openApp', choice.id) ?? false;
  }

  static Future<bool> openOfficialPage(BankAppChoice choice) async {
    if (!ios) {
      return false;
    }
    return await _channel.invokeMethod<bool>('openOfficialPage', choice.id) ??
        false;
  }

  static Future<void> copyAccount(String number) async {
    await _channel.invokeMethod<void>('copyAccount', number);
  }
}
