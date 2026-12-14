import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'bot_updater.dart';

export 'bot_updater.dart'
    show
        BotManifestFile,
        BotUpdateApplyPlan,
        BotUpdateInfo,
        BotUpdateProgress,
        buildBotDownloadUrls,
        checkBotUpdate,
        downloadAndStageBotUpdate,
        launchBotUpdateSwapAndExit;

class BotUpdateDialog extends StatefulWidget {
  const BotUpdateDialog({
    super.key,
    this.checkUpdateFn,
    this.applyUpdateFn,
  });

  final Future<BotUpdateInfo> Function()? checkUpdateFn;
  final Future<void> Function(
    BotUpdateInfo info,
    void Function(BotUpdateProgress progress) onProgress,
  )? applyUpdateFn;

  @override
  State<BotUpdateDialog> createState() => _BotUpdateDialogState();
}

class _BotUpdateDialogState extends State<BotUpdateDialog> {
  late Future<BotUpdateInfo> _check = _runCheck();
  bool _releasePageUnavailable = false;
  bool _applying = false;
  BotUpdateProgress? _progress;
  String? _applyError;

  Future<BotUpdateInfo> _runCheck() => (widget.checkUpdateFn ?? checkBotUpdate)();

  Future<void> _openReleasePage() async {
    try {
      if (await launchUrl(
        Uri.parse(kBotReleasesUrl),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {
      // Show the address so it can still be opened manually.
    }
    if (mounted) setState(() => _releasePageUnavailable = true);
  }

  Future<void> _startInAppUpdate(BotUpdateInfo info) async {
    if (_applying) return;
    setState(() {
      _applying = true;
      _applyError = null;
      _progress = const BotUpdateProgress(
        stage: 'downloading',
        message: '正在准备下载新版 Tomoe Bot…',
      );
    });
    void onProgress(BotUpdateProgress p) {
      if (mounted) setState(() => _progress = p);
    }

    try {
      if (widget.applyUpdateFn != null) {
        await widget.applyUpdateFn!(info, onProgress);
      } else {
        final plan = await downloadAndStageBotUpdate(info, onProgress: onProgress);
        onProgress(
          BotUpdateProgress(
            stage: 'restarting',
            percent: 100,
            message: '校验通过（${plan.verifiedFileCount} 个文件），正在自动重启切换至 v${plan.version}…',
          ),
        );
        await launchBotUpdateSwapAndExit(plan);
      }
      if (mounted) {
        setState(() {
          _applying = false;
          _progress = BotUpdateProgress(
            stage: 'done',
            percent: 100,
            message: '更新已就绪，正在切换至 v${info.displayVersion}…',
          );
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _applying = false;
          _applyError = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<BotUpdateInfo>(
      future: _check,
      builder: (context, snapshot) {
        final checking = snapshot.connectionState == ConnectionState.waiting;
        final info = snapshot.data;
        final canSelfUpdate = info != null && !_applying;
        return AlertDialog(
          title: const Text('Bot 客户端更新'),
          scrollable: true,
          content: SizedBox(
            width: 420,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('发行渠道：tomoe1-1/tomoe-bot（支持 GitHub / Cloudflare 中转双源下载）'),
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
                  Text(
                    '最新版本：${info.latest}'
                    '${info.archiveSizeMb > 0 ? '（约 ${info.archiveSizeMb.toStringAsFixed(1)} MB）' : ''}',
                  ),
                  const SizedBox(height: 8),
                  Text(
                    info.hasUpdate
                        ? '发现新版 Bot，可直接在软件内一键下载、校验 SHA-256、自动备份旧版并重启切换（完整保留你的对话记录与调度配置）。'
                        : '当前已是最新版本，无需更新。后续发布新版时，此处会直接显示「一键下载并更新」；如需修复程序文件，也可在软件内一键重装当前版。',
                    style: const TextStyle(fontSize: 13),
                  ),
                ] else
                  Text('检查更新失败：${snapshot.error}'),
                if (_applying || _progress != null) ...[
                  const SizedBox(height: 12),
                  LinearProgressIndicator(
                    value: (_progress != null && _progress!.percent > 0)
                        ? (_progress!.percent / 100.0).clamp(0.0, 1.0)
                        : null,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _progress?.message ?? '正在更新…',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF91E6DF)),
                  ),
                ],
                if (_applyError != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    '软件内更新失败：$_applyError',
                    style: const TextStyle(fontSize: 12, color: Colors.orangeAccent),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    '可点击「一键下载并更新」重试，或点击「打开发布页」手动下载。',
                    style: TextStyle(fontSize: 11.5, color: Colors.white60),
                  ),
                ],
                if (_releasePageUnavailable) ...[
                  const SizedBox(height: 12),
                  const Text('无法打开浏览器，请复制发布页地址：'),
                  const SelectableText(kBotReleasesUrl),
                ],
              ],
            ),
          ),
          actions: [
            if (info != null && !info.hasUpdate) ...[
              TextButton(
                onPressed: _applying ? null : _openReleasePage,
                child: const Text('打开发布页'),
              ),
              TextButton(
                onPressed: (checking || _applying)
                    ? null
                    : () => setState(() {
                          _applyError = null;
                          _progress = null;
                          _check = _runCheck();
                        }),
                child: const Text('重新检查'),
              ),
              OutlinedButton.icon(
                onPressed: canSelfUpdate ? () => _startInAppUpdate(info) : null,
                icon: const Icon(Icons.system_update_alt, size: 16),
                label: Text(_applying ? '更新中…' : '一键重装当前版'),
              ),
              FilledButton(
                onPressed: _applying ? null : () => Navigator.pop(context),
                child: const Text('关闭'),
              ),
            ] else ...[
              TextButton(
                onPressed: _applying ? null : () => Navigator.pop(context),
                child: const Text('关闭'),
              ),
              TextButton(
                onPressed: (checking || _applying)
                    ? null
                    : () => setState(() {
                          _applyError = null;
                          _progress = null;
                          _check = _runCheck();
                        }),
                child: const Text('重新检查'),
              ),
              if (info != null && info.hasUpdate) ...[
                TextButton(
                  onPressed: _applying ? null : _openReleasePage,
                  child: const Text('打开发布页'),
                ),
                FilledButton.icon(
                  onPressed: canSelfUpdate ? () => _startInAppUpdate(info) : null,
                  icon: const Icon(Icons.system_update_alt, size: 16),
                  label: Text(_applying ? '更新中…' : '一键下载并更新'),
                ),
              ] else
                FilledButton(
                  onPressed: _applying ? null : _openReleasePage,
                  child: const Text('打开发布页'),
                ),
            ],
          ],
        );
      },
    );
  }
}
