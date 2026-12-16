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
    // 上游独有保留（去重后 21 个）
    for (var name in [
      'get_request_messages',
      'get_ssl_proxying_list',
      'update_breakpoint',
      'update_block',
      'update_map_local',
      'update_redirect',
      'update_rewrite',
      'get_rewrite_detail',
      'list_host_filters',
      'add_host_filter',
      'remove_host_filter',
      'set_host_filter_enabled',
      'get_script_template',
      'get_script_detail',
      'enable_ssl_proxying',
      'set_system_proxy',
      'get_certificate_status',
      'send_request',
      'add_favorite',
      'clear_session',
      'generate_code',
    ]) {
      expect(names, contains(name), reason: 'missing upstream-unique tool $name');
    }
    // 与自研重叠的上游工具不得注册（只保留自研名称）
    for (var name in [
      'list_flows',
      'search_flows',
      'get_flow_detail',
      'get_flow_body',
      'get_flow_messages',
      'list_histories',
      'export_flow_curl',
      'list_rules',
      'create_breakpoint',
      'create_block',
      'remove_block',
      'create_map_local',
      'create_redirect',
      'create_rewrite',
      'create_script',
      'update_script',
      'toggle_recording',
      'set_hosts_enabled',
      'replay_flow',
    ]) {
      expect(names, isNot(contains(name)), reason: 'overlapping upstream tool must be deduped: $name');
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
    // 自研 64 + 新增功能 18 + 上游独有 21 = 103，无重叠
    expect(names.length, 103);
  });
}
