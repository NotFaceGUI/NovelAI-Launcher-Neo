import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/agent_types.dart';
import 'package:nai_launcher/presentation/prompt_assistant/models/agent_protocol.dart';
import 'package:nai_launcher/presentation/prompt_assistant/models/prompt_assistant_models.dart';
import 'package:nai_launcher/presentation/prompt_assistant/services/provider_adapters/openai_chat_completions_adapter.dart';
import 'package:nai_launcher/presentation/prompt_assistant/services/provider_adapters/openai_responses_adapter.dart';
import 'package:nai_launcher/presentation/prompt_assistant/services/provider_adapters/opencode_headers.dart';
import 'package:nai_launcher/presentation/prompt_assistant/services/provider_adapters/prompt_assistant_adapter.dart';

void main() {
  group('OpenCode request headers', () {
    test('adds a stable session and app identity for the preset', () {
      final provider = ProviderPreset.opencode.createConfig();
      final headers = openCodeRequestHeaders(
        provider: provider,
        sessionId: 'session-123',
      );

      expect(headers['x-opencode-session'], 'session-123');
      expect(headers['User-Agent'], openCodeClientUserAgent);
    });

    test(
      'detects OpenCode custom base URLs and preserves existing headers',
      () {
        const provider = ProviderConfig(
          id: 'custom',
          name: 'Custom',
          baseUrl: 'https://opencode.ai/inference/openai/v1',
        );
        final headers = <String, dynamic>{
          'user-agent': 'my-client/1.0',
          'X-OpenCode-Session': 'existing',
        };

        applyOpenCodeRequestHeaders(
          headers,
          provider: provider,
          sessionId: 'new-session',
        );

        expect(headers['user-agent'], 'my-client/1.0');
        expect(headers['X-OpenCode-Session'], 'existing');
        expect(headers.keys.where((key) => key == 'User-Agent'), isEmpty);
      },
    );

    test('leaves unrelated providers untouched', () {
      const provider = ProviderConfig(
        id: 'other',
        name: 'Other',
        baseUrl: 'https://api.example.com/v1',
      );

      expect(
        openCodeRequestHeaders(provider: provider, sessionId: 'session'),
        isEmpty,
      );
    });

    test(
      'Responses adapter sends OpenCode headers on complete and agent',
      () async {
        final transport = _CapturingTransport(
          (options) => options.path.endsWith('/responses')
              ? const _TransportRequest(
                  body: '{"output_text":"ok"}',
                  contentType: 'application/json',
                )
              : const _TransportRequest(body: '{}'),
        );
        final dio = Dio()..httpClientAdapter = transport;
        addTearDown(dio.close);
        final provider = ProviderPreset.opencodeGo.createConfig();
        const adapter = OpenAiResponsesAdapter();

        final text = await adapter.complete(
          dio: dio,
          request: PromptAssistantRequest(
            sessionId: 'session-1',
            provider: provider,
            model: 'kimi-k3',
            systemPrompt: 'system',
            userParts: [PromptAssistantContentPart.text('hello')],
            apiKey: 'key',
          ),
          cancelToken: CancelToken(),
        );
        expect(text, 'ok');
        expect(
          transport.requests.single.headers['x-opencode-session'],
          'session-1',
        );
        expect(
          transport.requests.single.headers['User-Agent'],
          openCodeClientUserAgent,
        );

        transport.requests.clear();
        transport.nextBody =
            'event: response.completed\ndata: {"response":{}}\n\n';
        transport.contentType = 'text/event-stream';
        final events = await adapter
            .completeAgent(
              dio: dio,
              request: AgentChatRequest(
                sessionId: 'session-2',
                provider: provider,
                model: 'kimi-k3',
                systemPrompt: 'system',
                messages: [UserMessage.text('hello')],
                tools: const [],
                apiKey: 'key',
              ),
              cancelToken: CancelToken(),
            )
            .toList();

        expect(events.whereType<AgentWireFinish>(), hasLength(1));
        expect(
          transport.requests.single.headers['x-opencode-session'],
          'session-2',
        );
      },
    );

    test('Chat adapter sends OpenCode headers and max_tokens', () async {
      final transport = _CapturingTransport(
        (_) => const _TransportRequest(
          body: '{"choices":[{"message":{"content":"ok"}}]}',
          contentType: 'application/json',
        ),
      );
      final dio = Dio()..httpClientAdapter = transport;
      addTearDown(dio.close);
      final provider = ProviderPreset.opencode.createConfig().copyWith(
        protocol: ProviderProtocol.openaiChatCompletions,
      );

      final text = await const OpenAiChatCompletionsAdapter().complete(
        dio: dio,
        request: PromptAssistantRequest(
          sessionId: 'session-chat',
          provider: provider,
          model: 'kimi-k3',
          systemPrompt: 'system',
          userParts: [PromptAssistantContentPart.text('hello')],
          apiKey: 'key',
          maxOutputTokens: 128,
        ),
        cancelToken: CancelToken(),
      );

      expect(text, 'ok');
      final request = transport.requests.single;
      expect(request.headers['x-opencode-session'], 'session-chat');
      expect(request.headers['User-Agent'], openCodeClientUserAgent);
      final body = request.data as Map<String, dynamic>;
      expect(body['max_tokens'], 128);
      expect(body.containsKey('max_completion_tokens'), isFalse);
    });
  });
}

class _TransportRequest {
  const _TransportRequest({
    required this.body,
    this.contentType = 'application/json',
  });

  final String body;
  final String contentType;
}

class _CapturingTransport implements HttpClientAdapter {
  _CapturingTransport(this.handler);

  final _TransportRequest Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];
  String? nextBody;
  String contentType = 'application/json';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final response = nextBody == null
        ? handler(options)
        : _TransportRequest(body: nextBody!, contentType: contentType);
    nextBody = null;
    return ResponseBody.fromString(
      response.body,
      200,
      headers: {
        Headers.contentTypeHeader: [response.contentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
