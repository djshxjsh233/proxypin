import 'package:flutter_test/flutter_test.dart';
import 'package:proxypin/mcp/capture/flow_store.dart';
import 'package:proxypin/mcp/mcp_extra_tools.dart';
import 'package:proxypin/mcp/mcp_tools.dart';
import 'package:proxypin/mcp/protocol/mcp_actions.dart';
import 'package:proxypin/mcp/protocol/mcp_server.dart';

/// 合并上游 MCP 后工具集完整性：自研工具保留、上游工具吸收、
/// 新增功能工具齐全、同名唯一。
void main() {
  test('merged MCP tool set is complete and unique', () async {
    var store = FlowStore();
    var actions = McpActions(store: store, redactEnabled: () => true);
    var extra = [...actions.tools(), ...await buildMcpTools(), ...buildExtraMcpTools()];
    var server = McpServer(store: store, redactEnabled: () => true, extraTools: extra);

    var response = await server.handle({'jsonrpc': '2.0', 'id': 1, 'method': 'tools/list'});
    var tools = (response!['result']['tools'] as List).cast<Map<String, dynamic>>();
    var names = tools.map((t) => t['name'] as String).toList();

    // 同名唯一
    expect(names.toSet().length, names.length, reason: 'duplicate tool names: $names');
    // 自研独有保留
    for (var name in [
      'run_device_shell',
      'sqlite_query',
      'get_logcat',
      'analyze_signature',
      'decrypt_body',
      'encrypt_body',
      'add_crypto_rule',
      'add_weak_network',
      'get_domain_summary',
      'set_app_whitelist',
      'start_vpn',
      'take_screenshot',
    ]) {
      expect(names, contains(name), reason: 'missing self-developed tool $name');
    }
    // 上游吸收
    for (var name in [
      'list_flows',
      'export_flow_curl',
      'generate_code',
      'get_certificate_status',
      'get_ssl_proxying_list',
      'send_request',
      'clear_session',
      'add_favorite',
      'set_system_proxy',
    ]) {
      expect(names, contains(name), reason: 'missing upstream tool $name');
    }
    // 新增功能对应工具
    for (var name in [
      'create_replay_task',
      'list_replay_tasks',
      'control_replay_task',
      'list_mqtt_connections',
      'get_mqtt_packets',
      'list_client_certificates',
      'update_client_certificate',
      'remove_client_certificate',
      'get_ca_status',
      'list_favorites',
      'remove_favorite',
      'rename_favorite',
      'list_environments',
      'set_active_environment',
      'render_environment_template',
      'list_report_servers',
      'add_report_server',
      'remove_report_server',
    ]) {
      expect(names, contains(name), reason: 'missing new-feature tool $name');
    }
    expect(names.length, greaterThanOrEqualTo(110));
  });
}
