import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';
import '../data/database_helper.dart';
import 'error_reporter.dart';

/// Gujarati + Hindi translation service for menu items.
///
/// Uses the free MyMemory translation API (https://mymemory.translated.net)
/// which is good enough for menu item names ("Paneer Butter Masala" →
/// "પનીર બટર મસાલા") and requires no API key. We keep this short, well-
/// documented, and fail-soft — if the network is down, the cashier can
/// still work (English-only display + print).
///
/// Two ways to use it:
///   1. `await translateOne('Paneer Butter Masala', lang: 'gu')` — single
///      item, returns the translated string ('' on failure).
///   2. `await translateAllMenuItems()` — bulk translates every menu item
///      that's missing a Gujarati/Hindi name, with a progress callback.
///
/// Caching: the translated value is written straight into the
/// `menu_items` table (columns `name_gu` / `name_hi`). That way the
/// network is hit once per item, ever.
class TranslationService {
  static final TranslationService _instance = TranslationService._();
  factory TranslationService() => _instance;
  TranslationService._();

  /// How long a single API call is allowed to take before we give up and
  /// keep the English name. 5s — MyMemory is usually <500ms.
  static const Duration _apiTimeout = Duration(seconds: 5);

  /// Throttle between calls. MyMemory free tier is ~5000 words/day per IP
  /// without a key, so we don't want to hammer it. 200ms is plenty fast
  /// for 200-item menus and stays under the limit.
  static const Duration _perCallDelay = Duration(milliseconds: 200);

  /// Translate a single English phrase to Gujarati or Hindi.
  /// Returns '' on any failure (caller falls back to English display).
  Future<String> translateOne(String text, {String lang = 'gu'}) async {
    final cleaned = text.trim();
    if (cleaned.isEmpty) return '';
    try {
      final uri = Uri.parse(
        'https://api.mymemory.translated.net/get?q=${Uri.encodeComponent(cleaned)}&langpair=en|$lang&de=support@renzopos.app',
      );
      final res = await http.get(uri).timeout(_apiTimeout);
      if (res.statusCode != 200) {
        debugPrint('TranslationService: HTTP ${res.statusCode} for "$cleaned"');
        return '';
      }
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final data = body['responseData'] as Map<String, dynamic>?;
      final translated = data?['translatedText'] as String?;
      if (translated == null || translated.isEmpty) return '';
      // MyMemory sometimes returns uppercase warning text instead of a
      // translation. Reject anything that looks suspicious.
      final t = translated.trim();
      if (t.toUpperCase() == cleaned.toUpperCase()) {
        // Same text in, same text out — MyMemory didn't have a match.
        return '';
      }
      // MyMemory wraps warnings in all-caps ("MYMEMORY WARNING..."). Reject.
      if (t.contains('WARNING') || t.contains('PLEASE REPORT')) {
        return '';
      }
      return t;
    } catch (e, st) {
      ErrorReporter.instance.report('translateOne failed for "$cleaned"', error: e, stack: st, source: 'TranslationService');
      return '';
    }
  }

  /// Translate both Gujarati AND Hindi for a single English text in
  /// parallel. Returns `(gu, hi)` — each may be '' on failure.
  Future<({String gu, String hi})> translateBoth(String text) async {
    final results = await Future.wait([
      translateOne(text, lang: 'gu'),
      translateOne(text, lang: 'hi'),
    ]);
    return (gu: results[0], hi: results[1]);
  }

  /// Bulk translate every menu item that's missing a Gujarati (or Hindi)
  /// name. Calls [onProgress] after each item so the UI can show a
  /// progress bar.
  ///
  /// `lang` is `'gu'`, `'hi'`, or `'both'`.
  ///
  /// Counts items translated, NOT language-API calls — i.e. an item with
  /// both Gujarati AND Hindi filled in counts as 1, not 2. This matches
  /// the cashier's mental model ("306 items translated") and avoids the
  /// confusing "602 of 306" message the early version produced.
  Future<TranslationResult> translateAllMenuItems({
    String lang = 'both',
    void Function(int done, int total)? onProgress,
  }) async {
    final db = await DatabaseHelper.database;
    final items = await db.query('menu_items', columns: ['id', 'name', 'name_gu', 'name_hi']);
    final total = items.length;
    int translated = 0;  // BUGFIX: count items, not language calls
    int skipped = 0;
    int failed = 0;
    int guTranslated = 0;
    int hiTranslated = 0;
    int guFailed = 0;
    int hiFailed = 0;
    final failures = <String>[];

    for (int i = 0; i < items.length; i++) {
      final row = items[i];
      final id = row['id'] as String;
      final name = (row['name'] as String?)?.trim() ?? '';
      final hasGu = (row['name_gu'] as String? ?? '').isNotEmpty;
      final hasHi = (row['name_hi'] as String? ?? '').isNotEmpty;

      if (name.isEmpty) {
        skipped++;
        onProgress?.call(i + 1, total);
        continue;
      }

      String? gu;
      String? hi;
      bool itemFailed = false;
      if ((lang == 'gu' || lang == 'both') && !hasGu) {
        final t = await translateOne(name, lang: 'gu');
        if (t.isEmpty) {
          itemFailed = true;
          guFailed++;
          failures.add('$name (gu)');
        } else {
          gu = t;
          guTranslated++;
        }
      }
      if ((lang == 'hi' || lang == 'both') && !hasHi) {
        final t = await translateOne(name, lang: 'hi');
        if (t.isEmpty) {
          itemFailed = true;
          hiFailed++;
          failures.add('$name (hi)');
        } else {
          hi = t;
          hiTranslated++;
        }
      }

      if (gu != null || hi != null) {
        try {
          final update = <String, dynamic>{};
          if (gu != null) update['name_gu'] = gu;
          if (hi != null) update['name_hi'] = hi;
          await db.update('menu_items', update, where: 'id = ?', whereArgs: [id]);
          translated++;
        } catch (e, st) {
          ErrorReporter.instance.report('DB update failed for $name', error: e, stack: st, source: 'TranslationService');
        }
      } else if (hasGu || hasHi) {
        // Nothing new to translate (already has at least one of gu/hi)
        skipped++;
      }

      if (itemFailed) failed++;

      // Throttle so we stay under MyMemory's free-tier limit
      if (i < items.length - 1) {
        await Future.delayed(_perCallDelay);
      }

      onProgress?.call(i + 1, total);
    }

    return TranslationResult(
      total: total,
      translated: translated,
      skipped: skipped,
      failed: failed,
      guTranslated: guTranslated,
      hiTranslated: hiTranslated,
      guFailed: guFailed,
      hiFailed: hiFailed,
      failures: failures,
    );
  }
}

class TranslationResult {
  final int total;
  /// Number of menu items that got at least one new translation written.
  /// (NOT the count of API calls — that would double-count when both
  /// Gujarati and Hindi are translated.)
  final int translated;
  final int skipped;
  final int failed;
  // Per-language breakdown so the snackbar can show useful detail
  // ("306 items translated, 300 Gujarati + 300 Hindi, 10 failed").
  final int guTranslated;
  final int hiTranslated;
  final int guFailed;
  final int hiFailed;
  final List<String> failures;
  TranslationResult({
    required this.total,
    required this.translated,
    required this.skipped,
    required this.failed,
    this.guTranslated = 0,
    this.hiTranslated = 0,
    this.guFailed = 0,
    this.hiFailed = 0,
    this.failures = const [],
  });
}
