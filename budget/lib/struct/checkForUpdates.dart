import 'dart:convert';

import 'package:budget/struct/settings.dart';
import 'package:http/http.dart' as http;

/// Where Kaashu's release APKs and notes are published.
const String kaashuReleasesUrl =
    "https://github.com/A0D1I2L3/Kaashu/releases";
const String _latestReleaseApiUrl =
    "https://api.github.com/repos/A0D1I2L3/Kaashu/releases/latest";

/// Result of asking GitHub for the latest published Kaashu release.
class UpdateCheckResult {
  const UpdateCheckResult({
    required this.updateAvailable,
    required this.currentVersion,
    required this.latestVersion,
    required this.releaseNotes,
    required this.releaseUrl,
  });

  final bool updateAvailable;
  final String currentVersion;
  final String latestVersion;
  final String releaseNotes;
  final String releaseUrl;
}

/// Compares dotted version strings numerically (`"6.0.0"` vs `"5.4.5"`).
///
/// Returns a positive number when [a] is newer than [b], a negative number
/// when it is older, and 0 when they are equal. Non-numeric parts are ignored.
int compareVersions(String a, String b) {
  List<int> parse(String version) {
    final cleaned =
        version.trim().replaceFirst(RegExp(r'^v', caseSensitive: false), '');
    return cleaned
        .split(RegExp(r'[.+-]'))
        .map((part) => int.tryParse(part.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();
  }

  final left = parse(a);
  final right = parse(b);
  final length = left.length > right.length ? left.length : right.length;
  for (var i = 0; i < length; i++) {
    final l = i < left.length ? left[i] : 0;
    final r = i < right.length ? right[i] : 0;
    if (l != r) return l.compareTo(r);
  }
  return 0;
}

/// Fetches the latest GitHub release and compares it with the installed
/// version. Throws on network/API errors so the caller can show a retry.
Future<UpdateCheckResult> checkForUpdates() async {
  final currentVersion = packageInfoGlobal?.version ?? "0.0.0";
  final response = await http.get(
    Uri.parse(_latestReleaseApiUrl),
    headers: const {"Accept": "application/vnd.github+json"},
  ).timeout(const Duration(seconds: 15));

  if (response.statusCode != 200) {
    throw Exception("Update check failed (HTTP ${response.statusCode})");
  }

  final data = jsonDecode(response.body) as Map<String, dynamic>;
  final tag = (data["tag_name"] as String?) ?? "";
  final latestVersion =
      tag.replaceFirst(RegExp(r'^v', caseSensitive: false), '');
  return UpdateCheckResult(
    updateAvailable: compareVersions(latestVersion, currentVersion) > 0,
    currentVersion: currentVersion,
    latestVersion: latestVersion.isEmpty ? currentVersion : latestVersion,
    releaseNotes: (data["body"] as String?) ?? "",
    releaseUrl: (data["html_url"] as String?) ?? kaashuReleasesUrl,
  );
}
