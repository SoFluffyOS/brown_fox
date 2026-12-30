import 'package:flutter/foundation.dart';

/// The words that the package shows, for apps in other languages.
@immutable
final class PdfLabels {
  const PdfLabels({
    this.highlight = 'Highlight',
    this.underline = 'Underline',
    this.delete = 'Delete',
    this.done = 'Done',
    this.clear = 'Clear',
    this.sign = 'Sign here',
    this.writeNote = 'Write a note',
    this.password = 'Password',
    this.passwordNeeded = 'This document needs a password.',
    this.passwordWrong = 'That is not the password.',
    this.open = 'Open',
  });

  final String highlight;
  final String underline;
  final String delete;
  final String done;
  final String clear;
  final String sign;
  final String writeNote;
  final String password;
  final String passwordNeeded;
  final String passwordWrong;
  final String open;

  @override
  bool operator ==(Object other) =>
      other is PdfLabels && listEquals(other._all, _all);

  @override
  int get hashCode => Object.hashAll(_all);

  List<String> get _all => [
    highlight, underline, delete, done, clear, sign, writeNote, password, //
    passwordNeeded, passwordWrong, open,
  ];
}
