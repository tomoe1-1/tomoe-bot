import 'dart:convert';

const legacyUnconfirmedAnswer = '此条旧回复未包含可确认的最终回答，可展开查看原文。';
const unconfirmedAnswer = '未获得可确认的中文最终回答；可展开查看服务返回的原文。';
const noFinalAnswer = '未获得最终回答；可展开“查看过程”检查服务已返回的内容。';
const legacyEchoAnswer = '此条旧回复仅复读了提问，未包含有效中文回答；可展开查看原文。';
const echoAnswer = '模型仅复读了你的提问，未给出有效中文回答；可切换中文模型后重试。';

bool isVisionModelId(String id) {
  final low = id.toLowerCase();
  return low.contains('-vl') ||
      low.contains('vl:') ||
      low.contains('omni') ||
      low.contains('vision');
}

bool isReasoningProneModelId(String id) {
  final low = id.toLowerCase();
  return low.contains('reasoning') ||
      low.contains('nemotron-3.5-super-vl') ||
      low.contains('nemotron-3-nano') ||
      low.contains('content-safety') ||
      low.contains('ultra-550');
}

bool isChinesePreferredModelId(String id) {
  final low = id.toLowerCase();
  if (isReasoningProneModelId(low)) return false;
  return low == 'kilo-auto/free' ||
      low == 'openrouter/free' ||
      low.contains('wujing') ||
      low.contains('jinchanzi') ||
      low.contains('wenshu') ||
      low.contains('xiaobailong') ||
      low.contains('ernie') ||
      low.contains('ling-') ||
      low.contains('xing4') ||
      low.contains('dots-') ||
      low.contains('qwen') ||
      low.contains('deepseek') ||
      low.contains('glm') ||
      low.contains('lightning') ||
      low.contains('flash');
}

/// Choose a chat model that favors direct Simplified Chinese replies for text,
/// and vision-capable models when an image is attached.
String? pickPreferredChatModel(
  List<Map<String, dynamic>> models, {
  bool hasImage = false,
  Set<String> exclude = const {},
}) {
  final ids = models
      .map((m) => '${m['id'] ?? ''}'.trim())
      .where((id) => id.isNotEmpty && !exclude.contains(id))
      .toList();
  if (ids.isEmpty) return null;
  if (hasImage) {
    for (final id in ids) {
      if (isVisionModelId(id) && !isReasoningProneModelId(id)) return id;
    }
    for (final id in ids) {
      if (isVisionModelId(id)) return id;
    }
    return ids.first;
  }
  if (ids.contains('kilo-auto/free')) return 'kilo-auto/free';
  for (final id in ids) {
    if (isChinesePreferredModelId(id)) return id;
  }
  for (final id in ids) {
    if (!isReasoningProneModelId(id)) return id;
  }
  return ids.first;
}

/// Display-only helper that keeps Chinese summary visible while folding raw
/// English Python tracebacks inside runtime messages without mutating history.
({String summary, String detail}) formatRuntimeDisplay(String raw) {
  const marker = 'Traceback (most recent call last):';
  final idx = raw.indexOf(marker);
  if (idx < 0) return (summary: raw, detail: '');
  final head = raw.substring(0, idx).trim();
  final trace = raw.substring(idx).trim();
  final lastLine = trace
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .lastOrNull ?? '';
  String hint = '';
  final low = '$head\n$lastLine'.toLowerCase();
  if (low.contains('image server connection failed')) {
    hint = '可能原因：OAS 图像服务（22269）未启动或连接超时，请先确认 OAS 与模拟器在线。';
  } else if (low.contains('22268') || low.contains('ocr server')) {
    hint = '可能原因：触发了旧版 OAS 22268 OCR 路径；新版 tomoe-ai 已在 :22271 内置本地 ONNX PP-OCRv6 + OpenCV，无需启动 22268。';
  } else if (low.contains('timeoutexpired') || low.contains('timed out')) {
    hint = '可能原因：本地服务响应超时，可展开技术详情核对。';
  } else if (low.contains('connectionrefused') || low.contains('winerror 10061')) {
    hint = '可能原因：目标本地服务未监听，请检查对应端口服务状态。';
  }
  final cleanHead = head.isNotEmpty ? head : '运行系统返回异常，已收起英文堆栈详情。';
  final summary = hint.isNotEmpty ? '$cleanHead\n$hint' : cleanHead;
  return (summary: summary, detail: trace);
}

/// Preserve returned originals, separate explicit process, and quarantine
/// unconfirmed legacy carriers without mining candidate sentences as finals.
class ChatContent {
  final String answer, process, original, notice, status, excerpt, excerptLabel, excerptKind;
  const ChatContent(
    this.answer,
    this.process, {
    this.original = '',
    this.notice = '',
    this.status = 'returned_final',
    this.excerpt = '',
    this.excerptLabel = '',
    this.excerptKind = '',
  });
  bool get hasFinal => answer.isNotEmpty;
  String get display => hasFinal
      ? answer
      : excerpt.isNotEmpty
          ? excerpt
          : notice.isNotEmpty
              ? notice
              : noFinalAnswer;

  static const processKeys = ['reasoning', 'reasoning_content', 'analysis', 'thinking', 'process'];
  static const processTypes = {
    'reasoning',
    'analysis',
    'thinking',
    'reasoning_text',
    'thinking_delta',
    'response.reasoning_text.delta',
    'response.reasoning_summary_text.delta',
  };

  static String text(dynamic value) {
    if (value is String) return value;
    if (value is List) return value.map(text).join();
    if (value is Map) {
      for (final key in ['text', 'content', 'thinking', 'summary']) {
        if (value.containsKey(key)) return text(value[key]);
      }
    }
    return '';
  }

  static ChatContent raw(dynamic value) {
    if (value is String) return ChatContent(value, '');
    if (value is List) {
      final parts = value.map(raw).toList();
      return ChatContent(parts.map((p) => p.answer).join(), parts.map((p) => p.process).join());
    }
    if (value is! Map) return const ChatContent('', '');
    if (processTypes.contains(value['type']) || const {'analysis', 'reasoning'}.contains(value['channel'])) {
      return ChatContent('', text(value['delta'] ?? value['text'] ?? value['thinking'] ?? value['content'] ?? value['summary']));
    }
    final processes = <String>[];
    for (final key in processKeys) {
      final part = text(value[key]);
      if (part.isNotEmpty && !processes.contains(part)) processes.add(part);
    }
    final extra = processes.join('\n');
    ChatContent withNested(dynamic child) {
      final part = raw(child);
      return ChatContent(part.answer, [extra, part.process].where((p) => p.isNotEmpty).join('\n'));
    }
    final explicit = <ChatContent>[for (final key in ['final', 'answer']) if (value.containsKey(key)) raw(value[key])];
    if (explicit.isNotEmpty) {
      final selected = explicit.firstWhere((p) => p.answer.trim().isNotEmpty, orElse: () => const ChatContent('', ''));
      return ChatContent(selected.answer, [extra, ...explicit.map((p) => p.process)].where((p) => p.isNotEmpty).join('\n'));
    }
    if (value['choices'] is List && (value['choices'] as List).isNotEmpty) {
      return withNested((value['choices'] as List).first);
    }
    for (final key in ['reply', 'message', 'delta', 'content', 'text', 'output']) {
      if (value.containsKey(key)) return withNested(value[key]);
    }
    return ChatContent('', extra);
  }

  static String outsideLiterals(String value) => value
      .replaceAll(RegExp(r'```[\s\S]*?(?:```|$)|`[^`\n]*`'), '')
      .replaceAll(RegExp(r'^\s*>.*$', multiLine: true), '')
      .replaceAll(RegExp(r'"[^"\n]*"|“[^”]*”|「[^」]*」|『[^』]*』'), '');

  static bool quotedRequest(String value) {
    if (RegExp(r'(?:不要|别|无需|不用|不必).{0,12}(?:原样|引用|引文|原文)|\b(?:do not|don.t|never)\b.{0,24}\b(?:quote|verbatim)', caseSensitive: false).hasMatch(value)) {
      return false;
    }
    return RegExp(r'原样|引用|引文|英文原文|原文示例|\b(?:quote|verbatim|literal excerpt)\b', caseSensitive: false).hasMatch(value);
  }

  static bool literalOrIdentifier(String answer) {
    final plain = outsideLiterals(answer).trim();
    if (!RegExp(r'[A-Za-z\u4e00-\u9fff]').hasMatch(plain)) return true;
    if (RegExp(r'^[A-Z][A-Z0-9_.+/-]{1,40}(?: +[A-Z0-9_.+/-]+){0,4}$').hasMatch(plain)) return true;
    if (RegExp(r'^(?:[A-Za-z][A-Za-z0-9_.+/-]*[0-9][A-Za-z0-9_.+/-]*(?: +[A-Z0-9_.+/-]+){0,3}|[A-Z][a-z]+(?:[A-Z][a-z]+)? +[A-Z]{2,}(?: +[A-Z0-9_.+/-]+){0,3})$').hasMatch(plain)) {
      return true;
    }
    return RegExp(r'^(?:python(?:3)?|pip(?:3)?|flutter|dart|git|npm|node|powershell|cmd)(?: +[^\n]+)?$').hasMatch(plain);
  }

  static const approvedExcerptLabel = '原文回答摘录（两种备选表述，身份未核实）';
  static final sectionHeading = RegExp(
    r'^[ \t]*(?:\#{1,6}[ \t]+)?(?:最终回答|最终答复|最终答案|final answer|final response)[ \t]*[:：][ \t]*',
    multiLine: true,
    caseSensitive: false,
  );
  static final approvedTail = RegExp(r'Better to answer directly: "([^"\n]+)" Or "([^"\n]+)" Since the user asked in Chinese, respond in$');

  // A display-only checksum plus exact length/tail identifies the user-picked
  // carrier without dependencies. NOT a security or task-completion proof.
  static int displayFingerprint(String value) {
    var hash = 2166136261;
    for (final byte in utf8.encode(value)) {
      hash = ((hash ^ byte) * 16777619) & 0xffffffff;
    }
    return hash;
  }

  static ({String text, String label, String kind}) answerExcerpt(
    String original, {
    bool historical = false,
    String previousUser = '',
    String source = 'model',
  }) {
    const none = (text: '', label: '', kind: '');
    if (original.isEmpty || source == 'runtime') return none;
    if (historical && original.length == 1992 && displayFingerprint(original) == 241127217) {
      final pair = approvedTail.firstMatch(original);
      if (pair != null) {
        return (text: '“${pair[1]}”\n或\n“${pair[2]}”', label: approvedExcerptLabel, kind: 'user_identified_history');
      }
    }
    final visible = original.replaceAllMapped(RegExp(r'```[\s\S]*?(?:```|$)|`[^`\n]*`'), (m) => ' ' * m[0]!.length);
    final headings = sectionHeading.allMatches(visible).toList();
    if (headings.length != 1) return none;
    var body = original.substring(headings.single.end).replaceFirst(RegExp(r'^[\r\n]+'), '');
    body = body.split(RegExp(r'\n[ \t]*\n|\n[ \t]*\#{1,6}[ \t]+|\n[ \t]*(?:分析|推理|过程|analysis|reasoning)[ \t]*[:：]', caseSensitive: false)).first.trim();
    final edgeQuotes = RegExp(r'^[ \t\r\n“”「」『』"]+|[ \t\r\n“”「」『』"]+$');
    final plain = body.replaceAll(edgeQuotes, ''), question = previousUser.replaceAll(edgeQuotes, '');
    if (!RegExp(r'[\u4e00-\u9fff]').hasMatch(body) ||
        plain.isEmpty ||
        plain.endsWith('?') ||
        plain.endsWith('？') ||
        (question.isNotEmpty && plain == question)) {
      return none;
    }
    final outside = outsideLiterals(body);
    if (RegExp(r'\b(?:the user|user)\s+(?:asks?|asked|wants?)\b|\b(?:I|we)\s+(?:should|must|need to)\b|\b(?:given constraints|better to answer|since the user)\b', caseSensitive: false).hasMatch(outside)) {
      return none;
    }
    for (final line in outside.split('\n')) {
      if (RegExp('[A-Za-z]').hasMatch(line) && !RegExp(r'[\u4e00-\u9fff]').hasMatch(line) && !literalOrIdentifier(line)) {
        return none;
      }
    }
    return (text: body, label: '原文回答摘录', kind: 'explicit_answer_section');
  }

  factory ChatContent.fromResponse(
    dynamic value, {
    bool historical = false,
    String previousUser = '',
    String source = 'model',
    bool applyPolicy = true,
  }) {
    final part = raw(value), tagged = splitTags(part.answer);
    final process = [part.process.trim(), tagged.process].where((p) => p.isNotEmpty).join('\n');
    var answer = tagged.answer, original = '', notice = '', status = answer.isEmpty ? 'missing_final' : 'returned_final';
    if (value is Map && const [2, '2'].contains(value['content_version']) && answer.isEmpty) {
      original = text(value['original']);
      notice = text(value['display_notice']);
      status = '${value['final_status'] ?? status}';
    }
    if (applyPolicy && answer.isNotEmpty && source != 'runtime' && source != 'agent') {
      final outside = outsideLiterals(answer);
      final quoteFrame = RegExp(r'^[^\n]{0,60}(?:引用|引文|原文|quote|excerpt|example)[^\n]{0,20}[:：]\s*(?:\n|["“>])', caseSensitive: false).hasMatch(answer);
      final quoteContext = quotedRequest(previousUser) || quoteFrame;
      final edgeQuotes = RegExp(r'^[ \t\r\n“”「」『』"]+|[ \t\r\n“”「」『』"]+$');
      final plainAnswer = answer.replaceAll(edgeQuotes, '').trim();
      final plainUser = previousUser.replaceAll(edgeQuotes, '').trim();
      final isEcho = plainUser.length >= 4 && plainAnswer == plainUser && !quoteContext;
      final signals = [
        RegExp(
          r"\b(?:the user|user)\s+(?:is asking|asks?|asked|wants?|requested|might be testing|did(?:n['’]t| not)\s+(?:ask|request))\b|\b(?:we have|there is)\s+a\s+user\s+(?:request|question|message)\b",
          caseSensitive: false,
        ),
        RegExp(
          r"\b(?:I|we)\s+(?:should|must|need to|shouldn['’]t|must not|cannot|can['’]t|can answer|can say|could respond|might need to)\b",
          caseSensitive: false,
        ),
        RegExp(
          r'\b(?:given (?:the )?constraints|better to (?:answer|respond)|since (?:the )?user|the (?:system|developer) (?:prompt|instructions?) (?:says?|tells?|requires?)|according to (?:the )?(?:system|developer) instructions?|follow (?:the )?(?:system|developer) instructions?|should (?:I|we) (?:answer|respond|ignore)|respond in chinese|must not fabricate|avoid fabricating|game system return)\b',
          caseSensitive: false,
        ),
      ];
      final hanCount = RegExp(r'[\u4e00-\u9fff]').allMatches(outside).length;
      final latinCount = RegExp('[A-Za-z]').allMatches(outside).length;
      final unconfirmed = outside.length >= 250 && latinCount >= 150 && signals.where((p) => p.hasMatch(outside)).length >= 3 && !quoteContext;
      final mostlyEnglish = (hanCount == 0 && latinCount > 0) || (latinCount >= 80 && hanCount < 12 && latinCount > hanCount * 10);
      if (isEcho) {
        original = answer;
        answer = '';
        status = 'echo_reply';
        notice = historical ? legacyEchoAnswer : echoAnswer;
      } else if (unconfirmed) {
        original = answer;
        answer = '';
        notice = historical ? legacyUnconfirmedAnswer : unconfirmedAnswer;
        status = historical ? 'legacy_unconfirmed_process' : 'unconfirmed_process';
      } else if (mostlyEnglish && !literalOrIdentifier(answer) && !quoteContext) {
        original = answer;
        answer = '';
        status = 'non_chinese_original';
        notice = historical
            ? '此条旧回复为非中文原文，已默认收起；可展开查看原文。'
            : '模型未提供简体中文最终回答；原文已保留，可展开查看。';
      }
    }
    var excerpt = (text: '', label: '', kind: '');
    if (applyPolicy && source != 'runtime' && source != 'agent') {
      if (answer.isNotEmpty) {
        final section = answerExcerpt(answer, previousUser: previousUser, source: source);
        final cleanStructured = value is Map &&
            sectionHeading.matchAsPrefix(answer) != null &&
            ['final', 'answer'].any((k) => value[k] is String && (value[k] as String).trim() == answer);
        final visibleHeading = sectionHeading.hasMatch(answer.replaceAllMapped(RegExp(r'```[\s\S]*?(?:```|$)|`[^`\n]*`'), (m) => ' ' * m[0]!.length));
        if (visibleHeading && !cleanStructured) {
          original = answer;
          answer = '';
          status = section.kind == 'explicit_answer_section' ? 'answer_section_excerpt' : 'unconfirmed_answer_section';
          notice = unconfirmedAnswer;
        }
      }
      if (answer.isEmpty) {
        excerpt = answerExcerpt(original.isNotEmpty ? original : process, historical: historical, previousUser: previousUser, source: source);
      }
    }
    return ChatContent(
      answer,
      process,
      original: original,
      notice: notice,
      status: status,
      excerpt: excerpt.text,
      excerptLabel: excerpt.label,
      excerptKind: excerpt.kind,
    );
  }

  factory ChatContent.fromHistory(Map saved, {String previousUser = ''}) {
    final source = '${saved['source'] ?? 'model'}';
    if (!const [2, '2'].contains(saved['content_version']) && saved['text'] is String) {
      // v19 itself invented final/has_final from a plain legacy text. Those
      // fields cannot overrule the original carrier's unconfirmed status.
      final carrier = ChatContent.fromResponse(
        {'final': saved['text'], 'process': saved['process']},
        historical: true,
        previousUser: previousUser,
        source: source,
      );
      if (carrier.status == 'legacy_unconfirmed_process') return carrier;
    }
    return ChatContent.fromResponse(
      (saved['has_final'] == false || saved['has_final'] == 'false') ? {...saved, 'final': ''} : saved,
      historical: true,
      previousUser: previousUser,
      source: source,
    );
  }

  static List<Map<String, String>> historyTurns(List<Map<String, dynamic>> messages) {
    final turns = <Map<String, String>>[];
    var previousUser = '';
    for (final m in messages) {
      final role = '${m['role'] ?? ''}';
      if (role == 'user') {
        previousUser = '${m['text'] ?? ''}';
        turns.add({'role': role, 'text': previousUser});
      } else if (role == 'assistant') {
        final content = ChatContent.fromHistory(m, previousUser: previousUser);
        if (content.hasFinal) turns.add({'role': role, 'text': content.answer});
      }
    }
    return turns;
  }

  static ChatContent splitTags(String text) {
    final finalText = StringBuffer(), process = StringBuffer();
    final stack = <String>[];
    final tokens = RegExp(r'```[\s\S]*?(?:```|$)|`[^`\n]*`|</?(?:think|analysis|reasoning)\s*>', caseSensitive: false);
    void append(String value) => (stack.isEmpty ? finalText : process).write(value);
    var offset = 0;
    for (final match in tokens.allMatches(text)) {
      append(text.substring(offset, match.start));
      final token = match.group(0)!;
      if (token.startsWith('`')) {
        append(token);
      } else if (token.startsWith('</')) {
        final name = token.substring(2, token.length - 1).trim().toLowerCase();
        if (stack.isNotEmpty && stack.last == name) {
          stack.removeLast();
        } else {
          append(token);
        }
      } else {
        stack.add(token.substring(1, token.length - 1).trim().toLowerCase());
      }
      offset = match.end;
    }
    append(text.substring(offset));
    return ChatContent(finalText.toString().trim(), process.toString().trim());
  }

  Map<String, dynamic> toResponse() => {
        'final': answer,
        'reply': display,
        'reasoning': process,
        'original': original,
        'display_notice': notice,
        'final_status': status,
        'answer_excerpt': excerpt,
        'excerpt_label': excerptLabel,
        'excerpt_kind': excerptKind,
        'content_version': 2,
        'has_final': hasFinal,
      };
}

/// SSE is collected until EOF and only then split, so partial <think> tags and
/// reasoning deltas are never painted as the answer while a stream is arriving.
Map<String, dynamic> decodeChatTransport(String body) {
  final trimmed = body.trimLeft();
  if (!trimmed.startsWith('data:') && !trimmed.startsWith('event:') && !trimmed.startsWith(':')) {
    final value = jsonDecode(body);
    if (value is! Map<String, dynamic>) throw const FormatException('对话响应不是对象');
    return value;
  }
  var finals = <String>[], processes = <String>[];
  final data = <String>[], meta = <String, dynamic>{};
  var complete = false;
  void consume() {
    if (data.isEmpty) return;
    final body = data.join('\n');
    data.clear();
    if (body.trim() == '[DONE]') {
      complete = true;
      return;
    }
    final event = jsonDecode(body);
    if (event is! Map) return;
    for (final key in ['model', 'used_model', 'tried_models']) {
      if (event.containsKey(key)) meta[key] = event[key];
    }
    final choices = event['choices'] is List ? event['choices'] as List : const [];
    if (choices.isNotEmpty && choices.first is Map && choices.first['finish_reason'] != null) {
      complete = true;
    }
    if (const ['response.completed', 'message_stop'].contains(event['type'])) {
      complete = true;
      if (event['response'] is Map) {
        final p = ChatContent.raw(event['response']);
        if (p.answer.isNotEmpty) finals = [p.answer];
        if (p.process.isNotEmpty) processes = [p.process];
        return;
      }
    }
    final p = ChatContent.raw(event);
    final snapshot = choices.isNotEmpty && choices.first is Map && (choices.first as Map).containsKey('message');
    if (snapshot) {
      if (p.answer.isNotEmpty) finals = [p.answer];
      if (p.process.isNotEmpty) processes = [p.process];
    } else {
      finals.add(p.answer);
      processes.add(p.process);
    }
  }
  for (final line in body.replaceAll('\r\n', '\n').split('\n')) {
    if (line.isEmpty) {
      consume();
    } else if (line.startsWith('data:')) {
      data.add(line.substring(5).replaceFirst(RegExp(r'^ *'), ''));
    }
  }
  consume();
  return {
    ...ChatContent.fromResponse({'final': finals.join(), 'reasoning': processes.join()}, applyPolicy: false).toResponse(),
    ...meta,
    'stream_complete': complete,
  };
}
