import '../../models/prompt_assistant_models.dart';

const openCodeClientUserAgent = 'Aaalice-NAI-Launcher-Neo';
const openCodeSessionHeader = 'x-opencode-session';

/// Matches Pi's OpenCode target detection: preset identity or the API host.
bool isOpenCodeRequestTarget(ProviderConfig provider) {
  if (provider.preset == ProviderPreset.opencode ||
      provider.preset == ProviderPreset.opencodeGo) {
    return true;
  }
  final host = Uri.tryParse(provider.baseUrl.trim())?.host.toLowerCase();
  return host == 'opencode.ai';
}

/// Request headers required by OpenCode inference endpoints.
///
/// OpenCode Go requires a stable per-conversation `x-opencode-session` so the
/// gateway can keep routing and prompt caching consistent. The app identifies
/// itself with its own product user agent as required by OpenCode Go docs.
Map<String, String> openCodeRequestHeaders({
  required ProviderConfig provider,
  String? sessionId,
}) {
  if (!isOpenCodeRequestTarget(provider)) return const {};
  final session = sessionId?.trim() ?? '';
  return {
    'User-Agent': openCodeClientUserAgent,
    if (session.isNotEmpty) openCodeSessionHeader: session,
  };
}

/// Adds OpenCode headers without overwriting caller-provided header values.
void applyOpenCodeRequestHeaders(
  Map<String, dynamic> headers, {
  required ProviderConfig provider,
  String? sessionId,
}) {
  for (final entry in openCodeRequestHeaders(
    provider: provider,
    sessionId: sessionId,
  ).entries) {
    final exists = headers.keys.any(
      (key) => key.toLowerCase() == entry.key.toLowerCase(),
    );
    if (!exists) {
      headers[entry.key] = entry.value;
    }
  }
}
