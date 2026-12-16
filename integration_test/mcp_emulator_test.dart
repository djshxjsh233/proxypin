import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:proxypin/mcp/mcp_service.dart';
import 'package:proxypin/ui/configuration.dart';

/// 模拟器实测：启动 MCP 服务（令牌鉴权），tools/list 去重计数，
/// 并逐类调用代表工具（自研/上游独有/新增功能）。
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('MCP service on device: auth + deduped tools + representative calls', (tester) async {
    var cfg = await AppConfiguration.instance;
    cfg.mcpEnabled = true;
    cfg.mcpAuthEnabled = true;
    await McpService.instance.start(cfg);
    addTearDown(() async => McpService.instance.stop());

    var port = McpService.instance.port!;
    var token = McpService.instance.token;
    expect(port, greaterThan(0));

    Future<Map<String, dynamic>> rpc(String method, [Map<String, dynamic>? params, bool auth = true]) async {
      var client = HttpClient();
      var req = await client.post('127.0.0.1', port, '/mcp');
      req.headers.contentType = ContentType.json;
      if (auth && token != null) req.headers.set('Authorization', 'Bearer $token');
      req.write(jsonEncode({'jsonrpc': '2.0', 'id': 1, 'method': method, 'params': params ?? {}}));
      var resp = await req.close();
      var body = await resp.transform(utf8.decoder).join();
      client.close();
      return {'status': resp.statusCode, 'body': body.isEmpty ? null : jsonDecode(body)};
    }

    // 无令牌应被拒（移动端默认鉴权）
    if (token != null) {
      var denied = await rpc('tools/list', {}, false);
      expect(denied['status'], isNot(200), reason: 'unauthenticated must be rejected: $denied');
    }

    var list = await rpc('tools/list');
    var tools = ((list['body'] as Map)['result']['tools'] as List).cast<Map>();
    var names = tools.map((t) => t['name'] as String).toList();
    expect(names.toSet().length, names.length, reason: 'duplicate tools');
    expect(names.length, 103, reason: 'deduped total 64+18+21');
    for (var dropped in ['list_flows', 'search_flows', 'create_breakpoint', 'replay_flow', 'toggle_recording']) {
      expect(names, isNot(contains(dropped)));
    }

    Future<dynamic> callTool(String name, [Map<String, dynamic> args = const {}]) async {
      var res = await rpc('tools/call', {'name': name, 'arguments': args});
      var result = (res['body'] as Map)['result'] as Map;
      expect(result['isError'], isNot(true), reason: '$name failed: $result');
      return jsonDecode((result['content'] as List).first['text'] as String);
    }

    // 自研独有
    await callTool('get_proxy_status');
    await callTool('get_request_list');
    await callTool('get_domain_summary');
    await callTool('list_crypto_rules');
    await callTool('list_weak_network');
    await callTool('get_app_whitelist');
    // 上游独有
    await callTool('get_ssl_proxying_list');
    await callTool('list_host_filters');
    await callTool('get_script_template');
    await callTool('get_certificate_status');
    // 新增功能
    await callTool('list_replay_tasks');
    await callTool('list_mqtt_connections');
    await callTool('list_client_certificates');
    await callTool('get_ca_status');
    await callTool('list_favorites');
    await callTool('list_environments');
    await callTool('list_report_servers');
  });
}
