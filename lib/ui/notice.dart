import 'package:flutter/material.dart';

extension AppNotice on ScaffoldMessengerState {
  void notice(String message) {
    showSnackBar(SnackBar(content: Text(message), showCloseIcon: true));
  }
}
