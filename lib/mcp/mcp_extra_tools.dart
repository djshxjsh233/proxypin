import 'dart:convert';

import 'package:proxypin/mcp/protocol/mcp_tool.dart';
import 'package:proxypin/network/bin/configuration.dart';
import 'package:proxypin/network/components/manager/client_cert_manager.dart';
import 'package:proxypin/network/components/manager/environment_manager.dart';
import 'package:proxypin/network/components/manager/report_server_manager.dart';
import 'package:proxypin/network/http/http.dart';
import 'package:proxypin/network/http/http_client.dart';
import 'package:proxypin/network/mqtt/mqtt_packet.dart';
import 'package:proxypin/network/util/crts.dart';
import 'package:proxypin/storage/favorites.dart';
import 'package:proxypin/ui/mobile/mobile.dart';
import 'package:proxypin/utils/replay_task.dart';

/// 合并上游 1.4.x 后新增功能的 MCP 工具。
///
/// 每个上游新功能（重放任务、MQTT 抓包、mTLS 客户端证书、自定义 CA、
/// 收藏管理、环境变量、上报服务器）都同步提供 MCP 调用入口，
/// 与自研 64 工具、上游 44 工具一起注册到同一 MCP 服务。
List<McpTool> buildExtraMcpTools() => [
      // ---------------- 重放任务 ----------------
      McpTool(
        name: 'create_replay_task',
        description: '创建定时/多次重放任务：按抓包序号 index 或收藏 favorite_id 取请求，'
            'count 次、initial_delay_ms 延时、fixed 固定间隔 interval_ms 或随机区间 min/max_interval_ms。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'index': {'type': 'integer', 'description': '抓包列表序号（get_request_list 下标）'},
            'favorite_id': {'type': 'string', 'description': '收藏 requestId，与 index 二选一'},
            'count': {'type': 'integer', 'description': '重放次数，默认 1'},
            'initial_delay_ms': {'type': 'integer', 'description': '首次延时毫秒，默认 0'},
            'fixed': {'type': 'boolean', 'description': '固定间隔，默认 true'},
            'interval_ms': {'type': 'integer', 'description': '固定间隔毫秒，默认 1000'},
            'min_interval_ms': {'type': 'integer'},
            'max_interval_ms': {'type': 'integer'},
          },
        },
        handler: _createReplayTask,
      ),
      McpTool(
        name: 'list_replay_tasks',
        description: '列出重放任务及状态（waiting/running/paused/completed/cancelled、已执行/总数、下次执行时间）。',
        inputSchema: {'type': 'object', 'properties': {}},
        handler: (_) async => {
          'tasks': ReplayTaskManager.instance.tasks.map(_taskJson).toList(),
          'activeCount': ReplayTaskManager.instance.activeCount,
        },
      ),
      McpTool(
        name: 'control_replay_task',
        description: '控制重放任务：action=pause|resume|cancel|remove|clear_finished。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'task_id': {'type': 'string'},
            'action': {
              'type': 'string',
              'enum': ['pause', 'resume', 'cancel', 'remove', 'clear_finished']
            },
          },
          'required': ['action'],
        },
        handler: _controlReplayTask,
      ),

      // ---------------- MQTT ----------------
      McpTool(
        name: 'list_mqtt_connections',
        description: '列出抓到的 MQTT 连接（host、包数量、首末包时间）。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'host': {'type': 'string', 'description': '按 host 模糊过滤'},
          },
        },
        handler: _listMqtt,
      ),
      McpTool(
        name: 'get_mqtt_packets',
        description: '查看某条 MQTT 连接的语义化报文：方向、类型、topic、packetId、CONNACK 码。'
            'index 为抓包列表序号；include_raw=true 附带原始包 base64（CONNECT 可能含账号密码，谨慎）。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'index': {'type': 'integer'},
            'offset': {'type': 'integer'},
            'limit': {'type': 'integer', 'description': '默认 100，最大 500'},
            'type': {'type': 'string', 'description': '按报文类型过滤，如 PUBLISH'},
            'topic_contains': {'type': 'string'},
            'include_raw': {'type': 'boolean'},
          },
          'required': ['index'],
        },
        handler: _getMqttPackets,
      ),

      // ---------------- mTLS / CA ----------------
      McpTool(
        name: 'list_client_certificates',
        description: '列出 mTLS 客户端证书（id/host/name/enabled/CN/过期），传 host 附带是否匹配。永不返回私钥。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'host': {'type': 'string'},
          },
        },
        handler: _listClientCerts,
      ),
      McpTool(
        name: 'update_client_certificate',
        description: '启停/改名/改 host 匹配的客户端证书，或开关 mTLS 总开关 manager_enabled。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'id': {'type': 'string'},
            'enabled': {'type': 'boolean'},
            'name': {'type': 'string'},
            'host': {'type': 'string'},
            'manager_enabled': {'type': 'boolean'},
          },
        },
        handler: _updateClientCert,
      ),
      McpTool(
        name: 'remove_client_certificate',
        description: '删除客户端证书（需 confirm=true）。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'id': {'type': 'string'},
            'confirm': {'type': 'boolean'},
          },
          'required': ['id', 'confirm'],
        },
        handler: _removeClientCert,
      ),
      McpTool(
        name: 'get_ca_status',
        description: '根 CA 状态：CN/颁发者/有效期/指纹/是否 CA/证书链是否存在/eMudhra 兼容链设置。移动端也可查。',
        inputSchema: {'type': 'object', 'properties': {}},
        handler: _getCaStatus,
      ),

      // ---------------- 收藏 ----------------
      McpTool(
        name: 'list_favorites',
        description: '列出收藏请求（id/name/method/url/status/消息数），支持 keyword 过滤。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'keyword': {'type': 'string'},
            'limit': {'type': 'integer'},
          },
        },
        handler: _listFavorites,
      ),
      McpTool(
        name: 'remove_favorite',
        description: '按收藏 id（requestId）删除收藏。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'id': {'type': 'string'},
          },
          'required': ['id'],
        },
        handler: _removeFavorite,
      ),
      McpTool(
        name: 'rename_favorite',
        description: '按收藏 id 改名。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'id': {'type': 'string'},
            'name': {'type': 'string'},
          },
          'required': ['id', 'name'],
        },
        handler: _renameFavorite,
      ),

      // ---------------- 环境变量 ----------------
      McpTool(
        name: 'list_environments',
        description: '列出环境变量组与当前激活环境；include_values=false 时值脱敏。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'include_values': {'type': 'boolean'},
          },
        },
        handler: _listEnvironments,
      ),
      McpTool(
        name: 'set_active_environment',
        description: '设置激活环境 id（空字符串清除）与环境变量总开关 enabled。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'id': {'type': 'string'},
            'enabled': {'type': 'boolean'},
          },
        },
        handler: _setActiveEnvironment,
      ),
      McpTool(
        name: 'render_environment_template',
        description: '用当前环境变量渲染 {{name}} 模板，验证变量替换结果。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'template': {'type': 'string'},
          },
          'required': ['template'],
        },
        handler: (args) async {
          var manager = await EnvironmentManager.instance;
          return {'rendered': manager.render(args['template'] as String?)};
        },
      ),

      // ---------------- 上报服务器 ----------------
      McpTool(
        name: 'list_report_servers',
        description: '列出上报服务器配置（名称/匹配 URL/服务器 URL/启用/压缩/分离上报）。',
        inputSchema: {'type': 'object', 'properties': {}},
        handler: (_) async {
          var manager = await ReportServerManager.instance;
          return {
            'servers': [
              for (var i = 0; i < manager.servers.length; i++) _reportServerJson(i, manager.servers[i])
            ]
          };
        },
      ),
      McpTool(
        name: 'add_report_server',
        description: '新增上报服务器：name/match_url/server_url，enabled/compression(none|gzip)/split_report 可选。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'name': {'type': 'string'},
            'match_url': {'type': 'string'},
            'server_url': {'type': 'string'},
            'enabled': {'type': 'boolean'},
            'compression': {'type': 'string', 'enum': ['none', 'gzip']},
            'split_report': {'type': 'boolean'},
          },
          'required': ['name', 'match_url', 'server_url'],
        },
        handler: _addReportServer,
      ),
      McpTool(
        name: 'remove_report_server',
        description: '按序号删除上报服务器。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'index': {'type': 'integer'},
          },
          'required': ['index'],
        },
        handler: _removeReportServer,
      ),
    ];

Map<String, dynamic> _err(String message) => {'error': message};

Map<String, dynamic> _taskJson(ReplayTask t) => {
      'taskId': t.id,
      'status': t.status.name,
      'executedCount': t.executedCount,
      'totalCount': t.totalCount,
      'remaining': t.remaining,
      'createdAt': t.createdAt.toIso8601String(),
      'nextRunAt': t.nextRunAt?.toIso8601String(),
      'method': t.request.method.name,
      'url': t.request.requestUrl,
    };

Future<Map<String, dynamic>> _createReplayTask(Map<String, dynamic> args) async {
  HttpRequest? request;
  var favoriteId = args['favorite_id'] as String?;
  if (favoriteId != null && favoriteId.isNotEmpty) {
    var favorites = await FavoriteStorage.favorites;
    for (var f in favorites) {
      if (f.request.requestId == favoriteId) request = f.request;
    }
    if (request == null) return _err('favorite not found: $favoriteId');
  } else {
    var index = args['index'] as int?;
    var source = MobileApp.container.source;
    if (index == null || index < 0 || index >= source.length) {
      return _err('index out of range, captured=${source.length}');
    }
    request = source[index];
  }
  var snapshot = request.copy(uri: request.requestUrl);
  var config = ReplayTaskConfig(
    count: (args['count'] as int?) ?? 1,
    initialDelay: (args['initial_delay_ms'] as int?) ?? 0,
    fixed: (args['fixed'] as bool?) ?? true,
    interval: (args['interval_ms'] as int?) ?? 1000,
    minInterval: (args['min_interval_ms'] as int?) ?? 500,
    maxInterval: (args['max_interval_ms'] as int?) ?? 3000,
  );
  var task = ReplayTaskManager.instance.start(
    request: snapshot,
    action: () {
      HttpClients.proxyRequest(snapshot.copy(uri: snapshot.requestUrl)).then((_) {}, onError: (_) {});
    },
    config: config,
  );
  return {'created': true, 'task': _taskJson(task)};
}

Future<Map<String, dynamic>> _controlReplayTask(Map<String, dynamic> args) async {
  var action = args['action'] as String?;
  var manager = ReplayTaskManager.instance;
  if (action == 'clear_finished') {
    manager.clearFinished();
    return {'ok': true, 'remaining': manager.tasks.length};
  }
  var taskId = args['task_id'] as String?;
  ReplayTask? task;
  for (var t in manager.tasks) {
    if (t.id == taskId) task = t;
  }
  if (task == null) return _err('task not found: $taskId');
  switch (action) {
    case 'pause':
      manager.pause(task);
      break;
    case 'resume':
      manager.resume(task);
      break;
    case 'cancel':
      manager.cancel(task);
      break;
    case 'remove':
      manager.remove(task);
      return {'ok': true, 'removed': taskId};
    default:
      return _err('unknown action: $action');
  }
  return {'ok': true, 'task': _taskJson(task)};
}

bool _isMqtt(HttpRequest r) => r.method == HttpMethod.mqtt || r.protocolVersion == 'MQTT';

Future<Map<String, dynamic>> _listMqtt(Map<String, dynamic> args) async {
  var host = (args['host'] as String?)?.toLowerCase();
  var source = MobileApp.container.source;
  var connections = <Map<String, dynamic>>[];
  for (var i = 0; i < source.length; i++) {
    var r = source[i];
    if (!_isMqtt(r)) continue;
    if (host != null && !r.requestUrl.toLowerCase().contains(host)) continue;
    connections.add({
      'index': i,
      'url': r.requestUrl,
      'packetCount': r.messages.length,
      'time': r.requestTime.toIso8601String(),
    });
  }
  return {'connections': connections, 'count': connections.length};
}

Future<Map<String, dynamic>> _getMqttPackets(Map<String, dynamic> args) async {
  var index = args['index'] as int?;
  var source = MobileApp.container.source;
  if (index == null || index < 0 || index >= source.length) {
    return _err('index out of range, captured=${source.length}');
  }
  var request = source[index];
  if (!_isMqtt(request)) return _err('request $index is not MQTT');
  var offset = (args['offset'] as int?) ?? 0;
  var limit = ((args['limit'] as int?) ?? 100).clamp(1, 500);
  var type = (args['type'] as String?)?.toUpperCase();
  var topicContains = args['topic_contains'] as String?;
  var includeRaw = args['include_raw'] == true;
  var frames = request.messages;
  var packets = <Map<String, dynamic>>[];
  for (var i = 0; i < frames.length; i++) {
    var frame = frames[i];
    MqttPacket packet;
    try {
      packet = MqttPacket.fromBytes(frame.payloadData, frame.isFromClient);
    } catch (_) {
      continue;
    }
    if (type != null && packet.typeName != type) continue;
    if (topicContains != null && !(packet.topic ?? '').contains(topicContains)) continue;
    packets.add({
      'index': i,
      'time': frame.time.toIso8601String(),
      'direction': packet.direction,
      'type': packet.type,
      'typeName': packet.typeName,
      'flags': packet.flags,
      'size': frame.payloadData.length,
      if (packet.topic != null) 'topic': packet.topic,
      if (packet.packetId != null) 'packetId': packet.packetId,
      if (packet.connackCode != null) 'connackCode': packet.connackCode,
      if (includeRaw) 'rawBase64': base64Encode(frame.payloadData),
    });
  }
  var total = packets.length;
  var page = packets.skip(offset).take(limit).toList();
  return {'packets': page, 'total': total, 'offset': offset, 'returned': page.length};
}

Future<Map<String, dynamic>> _listClientCerts(Map<String, dynamic> args) async {
  var manager = await ClientCertManager.instance;
  var host = args['host'] as String?;
  return {
    'managerEnabled': manager.enabled,
    'certificates': [
      for (var item in manager.list)
        {
          'id': item.id,
          'host': item.host,
          'name': item.name,
          'enabled': item.enabled,
          'certName': item.certName,
          'notAfter': item.notAfter,
          'isExpired': item.isExpired,
          if (host != null) 'matched': item.match(host),
        }
    ],
  };
}

Future<Map<String, dynamic>> _updateClientCert(Map<String, dynamic> args) async {
  var manager = await ClientCertManager.instance;
  if (args['manager_enabled'] is bool) manager.enabled = args['manager_enabled'] as bool;
  var id = args['id'] as String?;
  if (id != null) {
    ClientCertItem? item;
    for (var i in manager.list) {
      if (i.id == id) item = i;
    }
    if (item == null) return _err('certificate not found: $id');
    if (args['enabled'] is bool) item.enabled = args['enabled'] as bool;
    if (args['name'] is String) item.name = args['name'] as String;
    if (args['host'] is String) item.host = args['host'] as String;
  }
  await manager.flushConfig();
  return {'ok': true, 'managerEnabled': manager.enabled};
}

Future<Map<String, dynamic>> _removeClientCert(Map<String, dynamic> args) async {
  if (args['confirm'] != true) return _err('confirm=true required');
  var manager = await ClientCertManager.instance;
  var id = args['id'] as String?;
  ClientCertItem? item;
  for (var i in manager.list) {
    if (i.id == id) item = i;
  }
  if (item == null) return _err('certificate not found: $id');
  await manager.remove(item);
  return {'ok': true, 'removed': id};
}

Future<Map<String, dynamic>> _getCaStatus(Map<String, dynamic> args) async {
  var details = await CertificateManager.getCertificateDetails();
  var chainFile = await CertificateManager.certificateChainFile();
  var chainPresent = await chainFile.exists();
  var configuration = await Configuration.instance;
  return {
    'subject': details.subject.toString(),
    'issuer': details.issuer.toString(),
    'notBefore': details.validity.notBefore.toIso8601String(),
    'notAfter': details.validity.notAfter.toIso8601String(),
    'isExpired': details.validity.notAfter.isBefore(DateTime.now()),
    'serialNumber': details.serialNumber.toString(),
    'sha256Thumbprint': details.sha256Thumbprint,
    'isCA': details.extensions?.cA,
    'systemCertificateName': await CertificateManager.systemCertificateName(),
    'chainPresent': chainPresent,
    'emudhraChain': configuration.emudhraChain,
  };
}

Future<Map<String, dynamic>> _listFavorites(Map<String, dynamic> args) async {
  var favorites = await FavoriteStorage.favorites;
  var keyword = (args['keyword'] as String?)?.toLowerCase();
  var limit = ((args['limit'] as int?) ?? 100).clamp(1, 500);
  var items = <Map<String, dynamic>>[];
  for (var f in favorites) {
    var url = f.request.requestUrl;
    if (keyword != null &&
        !url.toLowerCase().contains(keyword) &&
        !(f.name ?? '').toLowerCase().contains(keyword)) {
      continue;
    }
    items.add({
      'id': f.request.requestId,
      'name': f.name,
      'method': f.request.method.name,
      'url': url,
      'status': f.response?.status.code,
      'websocketMessageCount': f.websocketMessageCount,
    });
    if (items.length >= limit) break;
  }
  return {'favorites': items, 'count': items.length, 'total': favorites.length};
}

Future<Map<String, dynamic>> _removeFavorite(Map<String, dynamic> args) async {
  var favorites = await FavoriteStorage.favorites;
  var id = args['id'] as String?;
  for (var f in favorites) {
    if (f.request.requestId == id) {
      await FavoriteStorage.removeFavorite(f);
      return {'ok': true, 'removed': id};
    }
  }
  return _err('favorite not found: $id');
}

Future<Map<String, dynamic>> _renameFavorite(Map<String, dynamic> args) async {
  var favorites = await FavoriteStorage.favorites;
  var id = args['id'] as String?;
  for (var f in favorites) {
    if (f.request.requestId == id) {
      f.name = args['name'] as String?;
      await FavoriteStorage.flushConfig();
      return {'ok': true, 'id': id, 'name': f.name};
    }
  }
  return _err('favorite not found: $id');
}

Future<Map<String, dynamic>> _listEnvironments(Map<String, dynamic> args) async {
  var manager = await EnvironmentManager.instance;
  var includeValues = args['include_values'] == true;
  return {
    'enabled': manager.enabled,
    'activeId': manager.activeId,
    'environments': [
      for (var env in manager.environments)
        {
          'id': env.id,
          'name': env.name,
          'isGlobal': env.isGlobal,
          'variables': [
            for (var v in env.variables)
              {'key': v.key, 'value': includeValues ? v.value : '***', 'enabled': v.enabled}
          ],
        }
    ],
  };
}

Future<Map<String, dynamic>> _setActiveEnvironment(Map<String, dynamic> args) async {
  var manager = await EnvironmentManager.instance;
  if (args['enabled'] is bool) manager.setEnabled(args['enabled'] as bool);
  if (args['id'] is String) {
    var id = args['id'] as String;
    manager.setActive(id.isEmpty ? null : id);
  }
  await manager.flushConfig();
  return {'ok': true, 'enabled': manager.enabled, 'activeId': manager.activeId};
}

Map<String, dynamic> _reportServerJson(int index, ReportServer s) => {
      'index': index,
      'name': s.name,
      'matchUrl': s.matchUrl,
      'serverUrl': s.serverUrl,
      'enabled': s.enabled,
      'compression': s.compression,
      'splitReport': s.splitReport,
    };

Future<Map<String, dynamic>> _addReportServer(Map<String, dynamic> args) async {
  var manager = await ReportServerManager.instance;
  var server = ReportServer(
    name: args['name'] as String,
    matchUrl: args['match_url'] as String,
    serverUrl: args['server_url'] as String,
    enabled: (args['enabled'] as bool?) ?? true,
    compression: args['compression'] as String?,
    splitReport: (args['split_report'] as bool?) ?? false,
  );
  await manager.add(server);
  return {'ok': true, 'index': manager.servers.length - 1};
}

Future<Map<String, dynamic>> _removeReportServer(Map<String, dynamic> args) async {
  var manager = await ReportServerManager.instance;
  var index = args['index'] as int?;
  if (index == null || index < 0 || index >= manager.servers.length) {
    return _err('index out of range, servers=${manager.servers.length}');
  }
  await manager.removeAt(index);
  return {'ok': true, 'removed': index, 'remaining': manager.servers.length};
}
