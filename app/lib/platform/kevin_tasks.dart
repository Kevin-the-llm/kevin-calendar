import 'dart:async';

import 'channel.dart';
import 'new_tab.dart';

/// Opens the Kevin Tasks app on a phone that has it, and else its [website].
/// Returns false when there is neither.
Future<bool> openKevinTasks(String? website) async {
  if (onAndroid) {
    final isOpened = await platformChannel.invokeMethod<bool>('openKevinTasks', {
      'website': website,
    });
    return isOpened ?? false;
  }
  if (website == null) return false;
  return openNewTab(website);
}

/// Lets the Kevin Tasks app on this phone get what changed, so that its reminders
/// ring at the new times. Nobody waits for it.
void tellKevinTasks() {
  if (onAndroid) unawaited(platformChannel.invokeMethod<void>('tellKevinTasks'));
}
