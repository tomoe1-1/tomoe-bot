import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pub_semver/pub_semver.dart';
import 'package:url_launcher/url_launcher.dart';

const _botReleases = 'https://github.com/tomoe1-1/tomoe-bot/releases/latest';
final _botManifest = Uri.parse('$_botReleases/download/manifest.json');

class BotUpdateInfo {
  const BotUpdateInfo({required this.installed, required this.latest});

  final Version installed;
  final Version latest;

  bool get hasUpdate => latest > installed;
}

Future<BotUpdateInfo> checkBotUpdate({http.Client? client}) async {
  final package = await PackageInfo.fromPlatform();
  final installed = Version.parse(
    [
      package.version,
      if (package.buildNumber.isNotEmpty) package.buildNumber,
    ].join('+'),
  );

  final httpClient = client ?? http.Client();
  try {
    final response = await httpClient
        .get(_botManifest)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('GitHub 返回 HTTP ${response.statusCode}');
    }
    final manifest = jsonDecode(utf8.decode(response.bodyBytes));
    if (manifest is! Map<String, dynamic> || manifest['version'] is! String) {
      throw const FormatException('Bot 发行清单缺少版本号');
    }
    final version = (manifest['version'] as String).trim();
    final latest = Version.parse(
      version.startsWith('v') ? version.substring(1) : version,
    );
    return BotUpdateInfo(installed: installed, latest: latest);
  } finally {
    if (client == null) httpClient.close();
  }
}

class BotUpdateDialog extends StatefulWidget {
  const BotUpdateDialog({super.key});

  @override
  State<BotUpdateDialog> createState() => _BotUpdateDialogState();
}

class _BotUpdateDialogState extends State<BotUpdateDialog> {
  late Future<BotUpdateInfo> _check = checkBotUpdate();
  bool _releasePageUnavailable = false;

  Future<void> _openReleasePage() async {
    try {
      if (await launchUrl(
        Uri.parse(_botReleases),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {
      // Show the address so it can still be opened manually.
    }
    if (mounted) setState(() => _releasePageUnavailable = true);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<BotUpdateInfo>(
      future: _check,
      builder: (context, snapshot) {
        final checking = snapshot.connectionState == ConnectionState.waiting;
        final info = snapshot.data;
        return AlertDialog(
          title: const Text('Bot 客户端更新'),
          scrollable: true,
          content: SizedBox(
            width: 380,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('独立发行渠道：tomoe1-1/tomoe-bot'),
                const SizedBox(height: 12),
                if (checking)
                  const Row(
                    children: [
                      SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 10),
                      Text('正在检查 Bot 更新…'),
                    ],
                  )
                else if (info != null) ...[
                  Text('当前版本：${info.installed}'),
                  Text('最新版本：${info.latest}'),
                  const SizedBox(height: 8),
                  Text(info.hasUpdate ? '发现新版 Bot，可从发布页下载。' : '当前版本无需更新。'),
                ] else
                  Text('检查更新失败：${snapshot.error}'),
                if (_releasePageUnavailable) ...[
                  const SizedBox(height: 12),
                  const Text('无法打开浏览器，请复制发布页地址：'),
                  const SelectableText(_botReleases),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('关闭'),
            ),
            TextButton(
              onPressed: checking
                  ? null
                  : () => setState(() => _check = checkBotUpdate()),
              child: const Text('重新检查'),
            ),
            FilledButton(
              onPressed: _openReleasePage,
              child: const Text('打开发布页'),
            ),
          ],
        );
      },
    );
  }
}
