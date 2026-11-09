import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:lumide_html_preview/src/fonts/disk_font_file.dart';
import 'package:lumide_html_preview/src/fonts/native_font_buffers.dart';

/// Runs [executable] with [arguments] and gives what it printed, or `null`
/// when it could not run or failed. A host that starts processes its own
/// way, as Lumide does, passes one to [SystemFonts.shared].
typedef FontCommandRunner =
    Future<String?> Function(String executable, List<String> arguments);

/// The fonts of the system this process runs on, read once and shared by
/// every page: on Linux what fontconfig lists, sorts and matches, as Chrome
/// asks it; on macOS and Windows the generic families Chrome names there,
/// every other name and fallback left to the platform.
abstract final class SystemFonts {
  static Future<PlatformFonts?>? _shared;

  /// The platform's fonts, read the first time they are asked for, off the
  /// frame: the few fontconfig commands run as processes and are answered
  /// once for the whole process.
  static Future<PlatformFonts?> shared({FontCommandRunner? run}) =>
      _shared ??= load(run: run ?? runCommand);

  /// Reads the platform's fonts afresh; [lang] is the browser's language,
  /// from the system locale when not given.
  static Future<PlatformFonts?> load({
    required FontCommandRunner run,
    String? lang,
  }) async {
    if (Platform.isMacOS) {
      return PlatformFonts(PlatformRulesCatalog.macOS, _loader());
    }
    if (Platform.isWindows) {
      return PlatformFonts(PlatformRulesCatalog.windows, _loader());
    }
    if (!Platform.isLinux) return null;
    final defaultLang = lang ?? localeLang(Platform.localeName);
    final snapshot = await readFontconfig(
      run,
      langs: [defaultLang, FontconfigCatalog.emojiLang],
      patterns: [
        ...FontconfigCatalog.commonPatterns,
        ...FontconfigCatalog.patternsFor(defaultLang),
      ],
    );
    if (snapshot == null) return null;
    return PlatformFonts(
      FontconfigCatalog(
        snapshot,
        defaultLang: defaultLang,
        learn: (lang, patterns) => readFontconfig(
          run,
          langs: [lang],
          patterns: patterns,
          withFaces: false,
        ),
      ),
      _loader(),
    );
  }

  /// Fonts from a recording of what fontconfig answered
  /// ([FontconfigSnapshot.toText]), for tools that compare pages with Chrome
  /// on the machine it was made on: the same answers every run.
  static PlatformFonts recorded(String text, {String defaultLang = 'en-us'}) =>
      PlatformFonts(
        FontconfigCatalog(
          FontconfigSnapshot.parse(text),
          defaultLang: defaultLang,
        ),
        _loader(),
      );

  /// Asks fontconfig for the faces (unless [withFaces] is off), the
  /// fallback order of each of [langs] and the font of each of [patterns],
  /// all at once; `null` when `fc-list` cannot run.
  static Future<FontconfigSnapshot?> readFontconfig(
    FontCommandRunner run, {
    required List<String> langs,
    required List<String> patterns,
    bool withFaces = true,
  }) async {
    final faces = switch (withFaces) {
      true => run('fc-list', FontconfigSnapshot.listArguments),
      false => Future<String?>.value(''),
    };
    final sorts = [
      for (final lang in langs)
        run('fc-match', FontconfigSnapshot.sortArguments(lang)),
    ];
    final matches = [
      for (final pattern in patterns)
        run('fc-match', FontconfigSnapshot.matchArguments(pattern)),
    ];
    final listed = await faces;
    if (listed == null) return null;
    // What fontconfig matches the missing names of a metric class to decides
    // whether the class stands in for them, as in Chrome.
    final substitutes = switch (withFaces) {
      true => FontconfigCatalog.substitutionPatterns(listed),
      false => const <String>[],
    };
    final substituted = [
      for (final pattern in substitutes)
        run('fc-match', FontconfigSnapshot.matchArguments(pattern)),
    ];
    final sorted = await Future.wait(sorts);
    final matched = await Future.wait(matches);
    final named = await Future.wait(substituted);
    return FontconfigSnapshot(
      faces: listed,
      sorts: {
        for (var at = 0; at < langs.length; at++) langs[at]: ?sorted[at],
      },
      matches: {
        for (var at = 0; at < patterns.length; at++) patterns[at]: ?matched[at],
        for (var at = 0; at < substitutes.length; at++)
          substitutes[at]: ?named[at],
      },
    );
  }

  /// The language tag fontconfig takes for the system locale [localeName],
  /// such as `en-us` for `en_US.UTF-8`.
  static String localeLang(String localeName) {
    final tag = localeName.split('.').first.split('@').first;
    final lower = tag.toLowerCase().replaceAll('_', '-');
    return switch (lower) {
      '' || 'c' || 'posix' => 'en-us',
      _ => lower,
    };
  }

  static SystemFontLoader _loader() => SystemFontLoader(
    open: DiskFontFile.open,
    buffers: NativeFontBuffers.forPlatform(),
  );

  /// The environment fontconfig is asked in: the process's own, except
  /// that under `flutter test`, which points fontconfig at its test fonts,
  /// it reads the system's, as the app does.
  static Map<String, String> _systemEnvironment() {
    final environment = Platform.environment;
    if (environment['FLUTTER_TEST'] != 'true') return environment;
    return {
      for (final MapEntry(:key, :value) in environment.entries)
        if (key != 'FONTCONFIG_FILE') key: value,
    };
  }

  /// Runs a fontconfig command as a process of this one.
  static Future<String?> runCommand(
    String executable,
    List<String> arguments,
  ) async {
    try {
      final result = await Process.run(
        executable,
        arguments,
        stdoutEncoding: utf8,
        environment: _systemEnvironment(),
        includeParentEnvironment: false,
      );
      if (result.exitCode != 0) return null;
      return switch (result.stdout) {
        final String text => text,
        _ => null,
      };
    } on ProcessException {
      return null;
    }
  }
}
