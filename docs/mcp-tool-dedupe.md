# MCP 工具去重对照表（合并上游 v1.4.2）

原则：功能相同只保留自研工具、名称统一；只有上游独有且自研没有的功能才新增。
最终注册 = 自研 64 + 新增功能 18 + 上游独有 21 = 103 个，无重叠。

## 上游工具 → 处理

| 上游工具 | 处理 | 保留的自研/独有工具 |
|---|---|---|
| get_proxy_status | 同名重叠，丢弃上游 | get_proxy_status（自研） |
| list_histories | 重叠丢弃 | get_histories |
| list_flows | 重叠丢弃 | get_request_list |
| search_flows | 重叠丢弃 | search_requests |
| get_flow_detail | 重叠丢弃 | get_request_detail |
| get_flow_body | 重叠丢弃（详情含请求/响应体） | get_request_detail |
| get_flow_messages | 独有（WS 帧分页/二进制 base64），改名保留 | get_request_messages |
| get_ssl_proxying_list | 独有保留 | get_ssl_proxying_list |
| export_flow_curl | 被 generate_code(curl) 覆盖，丢弃 | generate_code |
| list_rules | 重叠丢弃 | list_breakpoints/list_block_rules/list_map_rules/list_rewrite_rules/list_scripts/list_hosts |
| create_breakpoint | 重叠丢弃 | add_breakpoint |
| remove_breakpoint | 同名重叠，丢弃上游 | remove_breakpoint（自研） |
| update_breakpoint | 独有保留 | update_breakpoint |
| create_block | 重叠丢弃 | add_block_rule |
| remove_block | 重叠丢弃 | remove_block_rule |
| update_block | 独有保留 | update_block |
| create_map_local | 重叠丢弃 | add_map_rule |
| remove_map_rule | 同名重叠，丢弃上游 | remove_map_rule（自研） |
| update_map_local | 独有保留 | update_map_local |
| create_redirect | 重叠丢弃 | add_rewrite_rule(ruleType=redirect) |
| remove_rewrite_rule | 同名重叠，丢弃上游 | remove_rewrite_rule（自研） |
| update_redirect | 独有保留 | update_redirect |
| create_rewrite | 重叠丢弃，operations 高级操作并入自研工具 | add_rewrite_rule(operations=...) |
| update_rewrite | 独有保留 | update_rewrite |
| get_rewrite_detail | 独有保留 | get_rewrite_detail |
| list_hosts / add_host / remove_host | 同名不同功能：上游是 SSL 主机过滤黑白名单，自研是 Hosts 劫持；上游改名保留 | list_host_filters / add_host_filter / remove_host_filter（自研 list_hosts/add_host/remove_host 不变） |
| set_hosts_enabled | 独有保留，改名与主机过滤统一 | set_host_filter_enabled |
| create_script / update_script | 重叠丢弃 | create_or_update_script |
| get_script_template | 独有保留 | get_script_template |
| get_script_detail | 独有保留 | get_script_detail |
| remove_script | 同名重叠，丢弃上游 | remove_script（自研） |
| toggle_recording | 重叠丢弃 | start_capture / stop_capture |
| enable_ssl_proxying | 独有保留 | enable_ssl_proxying |
| set_system_proxy | 独有保留 | set_system_proxy |
| get_certificate_status | 独有保留（桌面 CA 信任状态；与新增 get_ca_status 证书详情不同） | get_certificate_status |
| replay_flow | 重叠丢弃 | replay_request |
| send_request | 独有保留 | send_request |
| add_favorite | 独有保留（配合新增 list/remove/rename_favorite） | add_favorite |
| clear_session | 独有保留 | clear_session |
| generate_code | 独有保留（curl/fetch/python） | generate_code |

上游独有保留共 21 个：get_request_messages、get_ssl_proxying_list、
update_breakpoint、update_block、update_map_local、update_redirect、update_rewrite、
get_rewrite_detail、list_host_filters、add_host_filter、remove_host_filter、
set_host_filter_enabled、get_script_template、get_script_detail、
enable_ssl_proxying、set_system_proxy、get_certificate_status、send_request、
add_favorite、clear_session、generate_code。

自研 get_request_list/get_request_detail 已补 `id` 字段，供 add_favorite、
generate_code、get_request_messages 按 id 定位。
