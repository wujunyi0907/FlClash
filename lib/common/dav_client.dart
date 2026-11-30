import 'dart:async';
import 'dart:io' as io;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/foundation.dart';

typedef DAVClientFactory = DAVClient Function(DAVProps props);

String _backupTimestamp(DateTime time) => time
    .toUtc()
    .toIso8601String()
    .substring(0, 19)
    .replaceAll('-', '')
    .replaceAll(':', '')
    .replaceFirst('T', '_');

class DAVClient {
  DAVClient(DAVProps dav)
    : _transport = DAVTransport(
        uri: dav.uri,
        user: dav.user,
        password: dav.password,
      ),
      fileName = dav.fileName;

  final DAVTransport _transport;
  final String fileName;

  Future<bool> ping() async {
    try {
      await _transport.options('/');
      return true;
    } catch (e) {
      commonPrint.log(
        'dav ping error ${e.toString()}',
        logLevel: LogLevel.warning,
      );
      return false;
    }
  }

  String get root => '/$appName';

  Future<void> upload(String localPath, {required String version}) async {
    final timestamp = _backupTimestamp(DateTime.now());
    final platform = io.Platform.operatingSystem;
    final safeVersion = version.replaceAll(RegExp(r'[^a-zA-Z0-9.+-]'), '-');
    final name =
        '${appName}_${platform}_${safeVersion}_${timestamp}_$uuidV4.zip';
    await _transport.mkcol(root);
    await _transport.put(
      '$root/$name',
      await io.File(localPath).readAsBytes(),
      onlyIfAbsent: true,
    );
  }

  Future<List<String>> backups() async {
    final names = await _transport.list(root);
    final result = [
      for (final name in names)
        if (DAVBackup.parse(name) case final backup?)
          (name: name, time: backup.time)
        else if (name == fileName || name == defaultDavFileName)
          (name: name, time: null),
    ];
    result.sort((a, b) {
      final aTime = a.time;
      final bTime = b.time;
      if (aTime == null) return bTime == null ? a.name.compareTo(b.name) : 1;
      if (bTime == null) return -1;
      final order = bTime.compareTo(aTime);
      return order == 0 ? a.name.compareTo(b.name) : order;
    });
    return result.map((item) => item.name).toList();
  }

  Future<void> download(String localPath, {String? name}) async {
    final selected = name ?? fileName;
    if (selected.isEmpty ||
        selected == '.' ||
        selected == '..' ||
        selected.contains('/') ||
        selected.contains('\\')) {
      throw const FormatException('Invalid WebDAV backup name');
    }
    final bytes = await _transport.get('$root/$selected');
    await io.File(localPath).safeWriteAsBytes(bytes);
  }
}

class DAVBackup {
  const DAVBackup({
    required this.platform,
    required this.version,
    required this.time,
  });

  final String platform;
  final String version;
  final DateTime time;

  static final _namePattern = RegExp(
    '^${RegExp.escape(appName)}'
    r'_([a-z]+)_([a-zA-Z0-9.+-]+)_(\d{8})_(\d{6})_[a-f0-9-]{36}\.zip$',
  );

  static DAVBackup? parse(String name) {
    final match = _namePattern.firstMatch(name);
    if (match == null) return null;
    final date = match[3]!;
    final time = match[4]!;
    final parsed = DateTime.tryParse('${date}T${time}Z');
    if (parsed == null || _backupTimestamp(parsed) != '${date}_$time') {
      return null;
    }
    return DAVBackup(platform: match[1]!, version: match[2]!, time: parsed);
  }
}

class DAVConnectionController extends ValueNotifier<bool?> {
  DAVConnectionController({DAVClientFactory? createClient})
    : _createClient = createClient ?? DAVClient.new,
      super(null);

  final DAVClientFactory _createClient;

  DAVProps? _lastProps;
  bool _hasUpdated = false;
  int _requestId = 0;
  bool _disposed = false;

  DAVClient? client;

  Future<void> update(DAVProps? props) async {
    final nextClient = props == null ? null : _createClient(props);
    client = nextClient;

    final rawProps = props?.copyWith(fileName: '');
    final rawLastProps = _lastProps?.copyWith(fileName: '');
    final isSameCredentials = _hasUpdated && rawProps == rawLastProps;
    _lastProps = props;
    _hasUpdated = true;
    if (isSameCredentials) {
      return;
    }

    final requestId = ++_requestId;
    value = null;
    final result = await nextClient?.ping() ?? false;
    if (!_disposed && requestId == _requestId) {
      value = result;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _requestId++;
    super.dispose();
  }
}
