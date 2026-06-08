/// Utilitaire pour corriger les problèmes d'encodage des caractères français
/// Ce fichier gère les problèmes de caractères accentués qui peuvent provenir
/// de l'API backend (encodage UTF-8 incorrect, double encodage, etc.)

import 'dart:convert';

class EncodingHelper {
  static final Map<String, String> _replacementChars = {
    '\uFFFD': '', // Character replacement symbol (losange avec ?)
  };

  static final Map<String, String> _commonAccents = {
    'Ã©': 'é',
    'Ã¨': 'è',
    'Ãª': 'ê',
    'Ã«': 'ë',
    'Ã ': 'à',
    'Ã ': 'à',
    'Ã¢': 'â',
    'Ã®': 'î',
    'Ã¯': 'ï',
    'Ã´': 'ô',
    'Ã»': 'û',
    'Ã§': 'ç',
    'Ã‰': 'É',
    'Ãˆ': 'È',
    'ÃŠ': 'Ê',
    'Ã‹': 'Ë',
    'Ã€': 'À',
    'ÃŽ': 'Î',
    'Ã"': 'Ï',
    'Ã"': 'Ô',
    'Ã»': 'Û',
    'Ã‡': 'Ç',
  };

  /// Correct common encoding issues for French accents
  /// This fixes problems like: Ã© → é, Ã¨ → è, Ã  → à, etc.
  static String fixEncoding(String text) {
    if (text.isEmpty) return text;

    String fixed = text;

    fixed = _fixReplacementChars(fixed);

    fixed = _fixDoubleEncoding(fixed);

    fixed = _fixCommonEncodingIssues(fixed);

    return fixed;
  }

  static String _fixReplacementChars(String text) {
    String result = text;
    for (final entry in _replacementChars.entries) {
      if (result.contains(entry.key)) {
        result = result.replaceAll(entry.key, entry.value);
      }
    }
    return result;
  }

  /// Fix double encoding issues
  /// Example: "Ã©" (UTF-8 bytes of "é" read as Latin-1) should become "é"
  static String _fixDoubleEncoding(String text) {
    // Try to detect if text might be double-encoded
    // Double-encoded French accents often appear as:
    // Ã© = é, Ã¨ = è, Ã  = à, Ã¢ = â, etc.

    String result = text;

    // First, handle the specific pattern: two characters starting with Ã followed by a specific character
    // This catches cases like: Ã© → é, Ã§ → ç, Ã  → à, etc.

    // French lowercase accents
    result = _replacePattern(result, 'Ã©', 'é');
    result = _replacePattern(result, 'Ã¨', 'è');
    result = _replacePattern(result, 'Ãª', 'ê');
    result = _replacePattern(result, 'Ã«', 'ë');
    result = _replacePattern(result, 'Ã ', 'à');
    result = _replacePattern(result, 'Ã ', 'à');
    result = _replacePattern(result, 'Ã¢', 'â');
    result = _replacePattern(result, 'Ã®', 'î');
    result = _replacePattern(result, 'Ã¯', 'ï');
    result = _replacePattern(result, 'Ã´', 'ô');
    result = _replacePattern(result, 'Ã»', 'û');
    result = _replacePattern(result, 'Ã§', 'ç');

    // Additional patterns that might appear
    result = _replacePattern(result, 'Ã©', 'é');
    result = _replacePattern(result, 'Ã¨', 'è');
    result = _replacePattern(result, 'Ã ', 'à');
    result = _replacePattern(result, 'Ã§', 'ç');

    // French uppercase accents
    result = _replacePattern(result, 'Ã‰', 'É');
    result = _replacePattern(result, 'Ãˆ', 'È');
    result = _replacePattern(result, 'ÃŠ', 'Ê');
    result = _replacePattern(result, 'Ã‹', 'Ë');
    result = _replacePattern(result, 'Ã€', 'À');
    result = _replacePattern(result, 'ÃŽ', 'Î');
    result = _replacePattern(result, 'Ã"', 'Ï');
    result = _replacePattern(result, 'Ã"', 'Ô');
    result = _replacePattern(result, 'Ã»', 'Û');
    result = _replacePattern(result, 'Ã‡', 'Ç');

    // Handle other common encoding issues (UTF-8 as Latin-1)
    result = _fixUtf8AsLatin1(result);

    // Only fix quote issues if we detected garbled patterns before
    if (_hasGarbledPatterns(text)) {
      final garbledQuotePatterns = ['â€™', 'â€œ', 'â€', 'â€"'];
      for (final pattern in garbledQuotePatterns) {
        if (result.contains(pattern)) {
          result = result.replaceAll('â€™', "'");
          result = result.replaceAll('â€œ', '"');
          result = result.replaceAll('â€', '"');
          result = result.replaceAll('â€"', '"');
          result = result.replaceAll('â€"', '"');
          result = result.replaceAll('â€"', '-');
          result = result.replaceAll('â€¢', '•');
          break;
        }
      }
    }

    return result;
  }

  /// Helper to replace pattern only if it exists (case sensitive)
  static String _replacePattern(
    String text,
    String pattern,
    String replacement,
  ) {
    if (text.contains(pattern)) {
      return text.replaceAll(pattern, replacement);
    }
    return text;
  }

  /// Fix UTF-8 bytes interpreted as Latin-1/Windows-1252
  static String _fixUtf8AsLatin1(String text) {
    try {
      if (!_hasGarbledPatterns(text)) {
        return text;
      }
      if (text.contains('Ã') || _hasGarbledAccents(text)) {
        final latin1Bytes = latin1.encode(text);
        final decoded = utf8.decode(latin1Bytes, allowMalformed: true);
        if (decoded != text &&
            !decoded.contains('Ã') &&
            !_hasGarbledAccents(decoded)) {
          return decoded;
        }
      }
    } catch (_) {}
    return text;
  }

  static bool _hasGarbledPatterns(String text) {
    return text.contains('Ã');
  }

  static bool _hasGarbledAccents(String text) {
    final garbledPatterns = [
      'Ã©',
      'Ã¨',
      'Ã ',
      'Ã¢',
      'Ã§',
      'Ã«',
      'Ã®',
      'Ã¯',
      'Ã´',
      'Ã»',
      'Ã',
      'â€',
    ];
    for (final pattern in garbledPatterns) {
      if (text.contains(pattern)) return true;
    }
    return false;
  }

  /// Fix other common encoding issues
  static String _fixCommonEncodingIssues(String text) {
    if (text.isEmpty) return text;

    try {
      if (!_hasGarbledPatterns(text) && !_hasGarbledAccents(text)) {
        return text;
      }
      if (_hasGarbledPatterns(text) || _hasGarbledAccents(text)) {
        final latin1Bytes = latin1.encode(text);
        final utf8String = utf8.decode(latin1Bytes, allowMalformed: true);
        if (utf8String != text) {
          return utf8String;
        }
      }
    } catch (_) {}

    return text;
  }

  /// Fix encoding for a map of data (useful for API responses)
  static Map<String, dynamic> fixMapEncoding(Map<String, dynamic> data) {
    final fixed = <String, dynamic>{};
    for (final entry in data.entries) {
      if (entry.value is String) {
        fixed[entry.key] = fixEncoding(entry.value as String);
      } else if (entry.value is Map) {
        fixed[entry.key] = fixMapEncoding(entry.value as Map<String, dynamic>);
      } else if (entry.value is List) {
        fixed[entry.key] = fixListEncoding(entry.value as List);
      } else {
        fixed[entry.key] = entry.value;
      }
    }
    return fixed;
  }

  /// Fix encoding for a list of data
  static List<dynamic> fixListEncoding(List<dynamic> list) {
    return list.map((item) {
      if (item is String) {
        return fixEncoding(item);
      } else if (item is Map) {
        return fixMapEncoding(item as Map<String, dynamic>);
      } else if (item is List) {
        return fixListEncoding(item);
      }
      return item;
    }).toList();
  }

  /// Clean text by removing common artifacts
  static String cleanText(String text) {
    if (text.isEmpty) return text;

    String cleaned = text;

    // Remove null characters
    cleaned = cleaned.replaceAll('\u0000', '');

    // Normalize whitespace
    cleaned = cleaned.replaceAll(RegExp(r'\s+'), ' ').trim();

    // Remove other common artifacts
    cleaned = cleaned.replaceAll('\\n', '\n');
    cleaned = cleaned.replaceAll('\\r', '\r');
    cleaned = cleaned.replaceAll('\\t', '\t');

    return cleaned;
  }
}

/// Extension to easily use encoding fixes on strings
extension StringEncodingFix on String {
  /// Fix encoding issues in this string
  String get fixed => EncodingHelper.fixEncoding(this);

  /// Clean this string
  String get cleaned => EncodingHelper.cleanText(this);
}
