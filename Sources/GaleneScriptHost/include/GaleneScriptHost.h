// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

#ifndef GALENE_SCRIPT_HOST_H
#define GALENE_SCRIPT_HOST_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
#define GALENE_NOEXCEPT noexcept
extern "C" {
#else
#define GALENE_NOEXCEPT
#endif

typedef enum galene_status {
    GALENE_OK = 0,
    GALENE_ERR_COMPILE = 1,
    GALENE_ERR_RUNTIME = 2,
    GALENE_ERR_MEMORY = 3,
    GALENE_ERR_TIMEOUT = 4,
    GALENE_ERR_INTERNAL = 6
} galene_status;

#define GALENE_CONFIG_DECLARATION_LIMIT 4096u
#define GALENE_CONFIG_BYTE_LIMIT 1048576u

typedef struct galene_config_span {
    const char *data;
    size_t length;
} galene_config_span;

#define GALENE_CONFIG_MAX_SAFE_INTEGER 9007199254740991ULL

typedef struct galene_config_word {
    galene_config_span text;
    uint64_t selector;
    double number;
    bool numeric;
} galene_config_word;

typedef uint32_t (*galene_settings_field)(void *context, uint32_t parent, galene_config_span key,
    size_t begin, size_t end, uint32_t line, bool literal, bool record);
typedef void (*galene_settings_formula)(void *context, uint32_t field, size_t begin, size_t end, uint32_t line);
typedef struct galene_settings_item {
    galene_config_span key;
    size_t begin, value_begin, end, separator;
    size_t list_position, index_begin, index_end;
} galene_settings_item;
typedef void (*galene_settings_constructor)(void *context, uint32_t field, size_t begin, size_t end,
    const galene_settings_item *items, size_t count);
typedef void (*galene_settings_comment)(void *context, size_t begin, size_t end);
typedef void (*galene_settings_return_site)(void *context, size_t begin, size_t end, uint32_t line, size_t insertion);
typedef void (*galene_settings_table)(void *context, const uint8_t *json, size_t length);

#define GALENE_CONFIG_MODULE_LIMIT 64u
#define GALENE_CONFIG_ERROR_CAPACITY 1024u
#define GALENE_CONFIG_COMMAND_LIMIT 64u
#define GALENE_CONFIG_LAUNCH_JOB_LIMIT 4u
#define GALENE_CONFIG_ARGC_LIMIT 64u
#define GALENE_CONFIG_GATHER_LIMIT 64u
#define GALENE_CONFIG_RULE_PASS_THROUGH_LIMIT 64u
#define GALENE_CONFIG_RULE_CHORD_BYTE_LIMIT 256u
#define GALENE_CONFIG_PLACEMENT_LIMIT 32u
#define GALENE_CONFIG_PLACEMENT_NAME_BYTE_LIMIT 255u
#define GALENE_CONFIG_PLACEMENT_COLUMN_COUNT_LIMIT 2147483647
#define GALENE_CONFIG_ARG_BYTE_LIMIT 4096u
#define GALENE_CONFIG_ARGV_BYTE_LIMIT 32768u
#define GALENE_CONFIG_BUNDLE_BYTE_LIMIT 255u
#define GALENE_CONFIG_NOTICE_BYTE_LIMIT 512u
#define GALENE_CONFIG_TIMER_LIMIT 16u
#define GALENE_CONFIG_TIMER_MINIMUM_SECONDS 1u
#define GALENE_CONFIG_READ_WORKSPACE_WINDOWS 1u
#define GALENE_CONFIG_READ_WINDOWS 2u
#define GALENE_CONFIG_READ_WORKSPACES 4u
#define GALENE_CONFIG_READ_MONITORS 8u
#define GALENE_CONFIG_READ_PLACEMENT 16u
#define GALENE_CONFIG_READ_FOCUS_TARGET 32u
#define GALENE_CONFIG_READ_LISTS 63u
#define GALENE_CONFIG_READ_FRAME_SHIFT 6u
#define GALENE_CONFIG_READ_WORKSPACE_WINDOW_FRAMES 64u
#define GALENE_CONFIG_READ_WINDOW_FRAMES 128u
#define GALENE_CONFIG_READ_MONITOR_FRAMES 512u
#define GALENE_CONFIG_READ_DWINDLE 4096u
#define GALENE_CONFIG_READ_COLUMN_SHIFT 13u
#define GALENE_CONFIG_READ_WORKSPACE_WINDOW_COLUMNS 8192u
#define GALENE_CONFIG_READ_WINDOW_COLUMNS 16384u

#define GALENE_CONFIG_READ_DETAIL_SHIFT 16u
#define GALENE_CONFIG_READ_WORKSPACE_WINDOW_DETAILS (1u << 16)
#define GALENE_CONFIG_READ_WINDOW_DETAILS (1u << 17)
#define GALENE_CONFIG_READ_WORKSPACE_DETAILS (1u << 18)
#define GALENE_CONFIG_READ_MONITOR_DETAILS (1u << 19)
#define GALENE_CONFIG_READ_APPS (1u << 20)
#define GALENE_CONFIG_READ_WORKSPACE_BAR (1u << 21)
#define GALENE_CONFIG_READ_RULES (1u << 22)
#define GALENE_CONFIG_READ_MARKS (1u << 24)
#define GALENE_CONFIG_READ_INACTIVE_DIMMING (1u << 25)

#define GALENE_CONFIG_SECTION_TRUNCATED 1u
#define GALENE_CONFIG_SECTION_FRAMES 2u
#define GALENE_CONFIG_SECTION_COLUMNS 4u
#define GALENE_CONFIG_SECTION_DETAILS 8u
#define GALENE_CONFIG_SECTION_DETAILS_TRUNCATED 16u
#define GALENE_CONFIG_FRAME_PRESENT 1u

#define GALENE_CONFIG_WINDOW_FLOATING 1u
#define GALENE_CONFIG_WINDOW_FULLSCREEN 2u
#define GALENE_CONFIG_WINDOW_MINIMIZED 4u
#define GALENE_CONFIG_WINDOW_NATIVE_FULLSCREEN 8u

#define GALENE_CONFIG_DETAIL_VISIBLE 1u
#define GALENE_CONFIG_DETAIL_APP_HIDDEN 2u
#define GALENE_CONFIG_DETAIL_NATIVE_FULLSCREEN 4u
#define GALENE_CONFIG_DETAIL_FORCE_TILE 8u
#define GALENE_CONFIG_DETAIL_FORCE_FLOAT 16u
#define GALENE_CONFIG_DETAIL_HIDDEN_SHIFT 5u
#define GALENE_CONFIG_DETAIL_WORKSPACE_INACTIVE 1u
#define GALENE_CONFIG_DETAIL_TAB_INACTIVE 2u
#define GALENE_CONFIG_DETAIL_LAYOUT_TRANSIENT 3u
#define GALENE_CONFIG_DETAIL_SCRATCHPAD 4u

#define GALENE_CONFIG_WORKSPACE_DETAIL_FOCUSED 1u
#define GALENE_CONFIG_WORKSPACE_DETAIL_VISIBLE 2u
#define GALENE_CONFIG_WORKSPACE_DETAIL_CURRENT 4u
#define GALENE_CONFIG_WORKSPACE_DETAIL_DWINDLE 8u
#define GALENE_CONFIG_WORKSPACE_DETAIL_COLUMNS 16u
#define GALENE_CONFIG_COLUMN_TABBED 1u
#define GALENE_CONFIG_COLUMN_VIEWPORT_SHIFT 1u
#define GALENE_CONFIG_COLUMN_VIEWPORT_BEFORE 0u
#define GALENE_CONFIG_COLUMN_VIEWPORT_INTERSECTING 1u
#define GALENE_CONFIG_COLUMN_VIEWPORT_AFTER 2u

#define GALENE_CONFIG_MONITOR_DETAIL_MAIN 1u
#define GALENE_CONFIG_MONITOR_DETAIL_CURRENT 2u
#define GALENE_CONFIG_MONITOR_DETAIL_HAS_NOTCH 4u
#define GALENE_CONFIG_MONITOR_DETAIL_NOTCH 8u
#define GALENE_CONFIG_MONITOR_DETAIL_VERTICAL 16u
#define GALENE_CONFIG_MONITOR_DETAIL_FULLSCREEN_OUTER_GAPS 32u
#define GALENE_CONFIG_MONITOR_BAR_FRAME_LIMIT 2u

#define GALENE_CONFIG_PLACEMENT_COLUMN 1u
#define GALENE_CONFIG_PLACEMENT_VERTICAL 2u

#define GALENE_CONFIG_FOCUS_TARGET_NATIVE_FULLSCREEN 1u

#define GALENE_CONFIG_SECTION_DWINDLE 64u
#define GALENE_CONFIG_SECTION_MARKS 65u
#define GALENE_CONFIG_SECTION_APPS 66u
#define GALENE_CONFIG_SECTION_RULES 67u
#define GALENE_CONFIG_SECTION_WORKSPACE_BAR 68u
#define GALENE_CONFIG_BAR_ROW_HEADER 1u
#define GALENE_CONFIG_BAR_ROW_DISPLAY 2u
#define GALENE_CONFIG_BAR_ROW_SCRATCHPAD 3u
#define GALENE_CONFIG_BAR_ROW_WORKSPACE 4u
#define GALENE_CONFIG_BAR_ROW_PILL 5u
#define GALENE_CONFIG_BAR_ENABLED 1u
#define GALENE_CONFIG_BAR_VISIBLE 2u
#define GALENE_CONFIG_BAR_LABELS 4u
#define GALENE_CONFIG_BAR_FOCUSED 8u
#define GALENE_CONFIG_SECTION_INACTIVE_DIMMING 69u
#define GALENE_CONFIG_DIMMING_ENABLED 1u
#define GALENE_CONFIG_DIMMING_LIGHT 2u
#define GALENE_CONFIG_RULE_ASSIGN_ALL_PRESENT 1u
#define GALENE_CONFIG_RULE_ASSIGN_ALL 2u
#define GALENE_CONFIG_RULE_INITIAL_SPAN 4u
#define GALENE_CONFIG_RULE_MIN_WIDTH 8u
#define GALENE_CONFIG_RULE_MIN_HEIGHT 16u
#define GALENE_CONFIG_RULE_SCRATCHPAD 32u
#define GALENE_CONFIG_RULE_VALID 64u
#define GALENE_CONFIG_RULE_PASS_THROUGH 128u
#define GALENE_CONFIG_RULE_EXEMPT_PRESENT 1u
#define GALENE_CONFIG_RULE_EXEMPT 2u
#define GALENE_CONFIG_DWINDLE_SPLIT 0u
#define GALENE_CONFIG_DWINDLE_LEAF 1u
#define GALENE_CONFIG_DWINDLE_HORIZONTAL 0u
#define GALENE_CONFIG_DWINDLE_VERTICAL 1u
#define GALENE_CONFIG_DWINDLE_LEFT 1u
#define GALENE_CONFIG_DWINDLE_RIGHT 2u
#define GALENE_CONFIG_DWINDLE_UP 3u
#define GALENE_CONFIG_DWINDLE_DOWN 4u
#define GALENE_CONFIG_DWINDLE_MEMBER_LIMIT 256u

#define GALENE_CONFIG_STORE_STRING_LIMIT 4096u
#define GALENE_CONFIG_STORE_KEY_LENGTH 64u
#define GALENE_CONFIG_STORE_LIST_LIMIT 64u
#define GALENE_CONFIG_STORE_DEPTH_LIMIT 8u
#define GALENE_CONFIG_STORE_BYTE_LIMIT 65536u
#define GALENE_CONFIG_STORE_WIRE_LIMIT 327680u
#define GALENE_CONFIG_STORE_WRITE_LIMIT 64u

#define GALENE_CONFIG_STORE_FALSE 1u
#define GALENE_CONFIG_STORE_TRUE 2u
#define GALENE_CONFIG_STORE_NUMBER 3u
#define GALENE_CONFIG_STORE_STRING 4u
#define GALENE_CONFIG_STORE_LIST 5u
#define GALENE_CONFIG_STORE_TABLE 6u

typedef struct galene_config_vm galene_config_vm;

typedef struct galene_config_timer {
    uint32_t callback_id;
    bool repeats;
    double seconds;
    uint32_t reads;
    double first_seconds;
} galene_config_timer;

typedef struct galene_config_rect {
    double x, y, width, height;
    bool present;
} galene_config_rect;

typedef enum galene_config_edge_kind {
    GALENE_EDGE_WORKSPACE, GALENE_EDGE_MONITOR, GALENE_EDGE_GEOMETRY, GALENE_WINDOW_TITLE,
    GALENE_WINDOW_MINIMIZED, GALENE_WINDOW_FULLSCREEN, GALENE_WINDOW_FLOATING,
    GALENE_EDGE_MISSED, GALENE_EDGE_APPEARANCE
} galene_config_edge_kind;

typedef struct galene_config_edge {
    galene_config_edge_kind kind;
    bool flag;
    uint64_t missed;
    galene_config_span id, name, previous_id, previous_name;
    galene_config_rect frame, previous_frame, visible_frame, previous_visible_frame;
} galene_config_edge;

typedef struct galene_config_trigger {
    galene_config_span id;
    galene_config_span bundle_id;
    galene_config_span name;
    galene_config_span layout;
    const galene_config_edge *edge;
    galene_config_span snapshot;
} galene_config_trigger;

typedef struct galene_config_launch_result {
    galene_config_span status, standard_output, standard_error, error;
    int32_t code, signal;
    bool has_code, has_signal, stdout_truncated, stderr_truncated;
} galene_config_launch_result;

typedef struct galene_config_location {
    uint32_t source_id;
    int line;
} galene_config_location;

typedef struct galene_config_module {
    uint32_t id;
    galene_config_span name;
    galene_config_span source;
} galene_config_module;

typedef bool (*galene_read_module)(void *context, uint32_t requester, galene_config_span spec,
    galene_config_module *module, char *error, size_t capacity);

galene_status galene_settings_evaluate(const char *filename, galene_config_span source, size_t heap_limit, uint64_t budget,
    void *context, galene_settings_field field, galene_settings_formula formula, galene_settings_constructor constructor,
    galene_settings_comment comment, galene_settings_return_site return_site,
    galene_settings_table table, galene_read_module read_module, galene_config_location *site, char *error, size_t capacity) GALENE_NOEXCEPT;

#define GALENE_NATIVE_BUDGET_INTERVAL 4096u

void galene_native_budget_expire_next_check(void) GALENE_NOEXCEPT;
bool galene_native_budget_cancel_expiry(void) GALENE_NOEXCEPT;

typedef enum galene_config_value_kind {
    GALENE_CONFIG_STRING,
    GALENE_CONFIG_NUMBER,
    GALENE_CONFIG_BOOLEAN
} galene_config_value_kind;

typedef struct galene_config_field {
    galene_config_span name;
    galene_config_value_kind kind;
    galene_config_span string_value;
    double number_value;
    bool bool_value;
} galene_config_field;

typedef struct galene_config_workspace_request {
    galene_config_span action;
    galene_config_field target;
    galene_config_field argument;
    bool has_argument;
    const galene_config_field *options;
    size_t option_count;
} galene_config_workspace_request;

typedef enum galene_config_effect_kind {
    GALENE_CONFIG_OPEN_APP,
    GALENE_CONFIG_RUN_PROGRAM,
    GALENE_CONFIG_SHOW_NOTICE
} galene_config_effect_kind;

typedef struct galene_config_dwindle_node {
    uint8_t kind;
    uint8_t orientation;
    double ratio;
    uint16_t first_member;
    uint16_t member_count;
    uint16_t active;
} galene_config_dwindle_node;

typedef struct galene_config_dwindle_tree {
    galene_config_span workspace_id;
    galene_config_span revision;
    uint8_t preselect;
    const galene_config_dwindle_node *nodes;
    size_t node_count;
    const galene_config_span *members;
    size_t member_count;
} galene_config_dwindle_tree;

typedef enum galene_config_batch_action {
    GALENE_CONFIG_BATCH_MOVE_TO_WORKSPACE,
    GALENE_CONFIG_BATCH_PLACE_IN_OWN_COLUMN
} galene_config_batch_action;

typedef struct galene_config_batch_row {
    galene_config_batch_action action;
    galene_config_span window_id;
    galene_config_span from_workspace_id;
    galene_config_span workspace_id;
    uint64_t slot;
} galene_config_batch_row;

typedef struct galene_config_store_read {
    char *bytes;
    size_t capacity;
    size_t size;
} galene_config_store_read;

typedef struct galene_config_store_callbacks {
    bool (*get)(void *context, galene_config_span key, galene_config_store_read *read, char *error, size_t capacity);
    bool (*set)(void *context, galene_config_span key, galene_config_span value,
        galene_config_location location, char *error, size_t capacity);
    bool (*clear)(void *context, const galene_config_span *key, galene_config_location location, char *error,
        size_t capacity);
} galene_config_store_callbacks;

typedef bool (*galene_config_rule_apply_callback)(void *context, const galene_config_field *target,
    galene_config_location location, char *error, size_t capacity);

typedef struct galene_config_binding_options {
    galene_config_span mode_key;
    galene_config_span mode;
    galene_config_span label;
    uint32_t reads;
    bool repeat_while_held;
    bool on_release;
} galene_config_binding_options;

typedef struct galene_config_filter_values {
    const galene_config_span *words;
    size_t count;
} galene_config_filter_values;

typedef struct galene_config_event_filter {
    galene_config_filter_values bundle_id, workspace, monitor;
} galene_config_event_filter;

typedef struct galene_config_named_function_options {
    uint32_t reads;
    const galene_config_event_filter *filter;
} galene_config_named_function_options;

typedef bool (*galene_config_launch_capture_callback)(void *context, const galene_config_span *words, size_t count,
    uint32_t callback_id, uint32_t reads, galene_config_location location, char *error, size_t capacity);

typedef bool (*galene_config_batch_callback)(void *context, const galene_config_batch_row *rows, size_t count,
    galene_config_location location, char *error, size_t capacity);

typedef enum galene_config_niri_placement_kind {
    GALENE_CONFIG_NIRI_PLACEMENT_DEFAULT = 0,
    GALENE_CONFIG_NIRI_PLACEMENT_OWN_COLUMN,
    GALENE_CONFIG_NIRI_PLACEMENT_FOCUSED_TAB
} galene_config_niri_placement_kind;

typedef struct galene_config_niri_placement {
    galene_config_niri_placement_kind kind;
    bool tabbed;
} galene_config_niri_placement;

typedef struct galene_config_placement_policy {
    galene_config_span match_bundle_id;
    galene_config_span match_workspace;
    galene_config_span match_display;
    galene_config_span workspace;
    bool has_niri;
    galene_config_niri_placement otherwise;
    int32_t at_column_count;
    galene_config_niri_placement at_count_action;
} galene_config_placement_policy;

typedef bool (*galene_config_placement_callback)(void *context, const galene_config_placement_policy *policy);

typedef struct galene_config_callbacks {
    bool (*resolve)(void *context, uint16_t group, const galene_config_word *words, size_t count,
        galene_config_location location, uint32_t *action_id, char *error, size_t capacity);
    bool (*bind)(void *context, galene_config_span chord, uint32_t action_id, galene_config_binding_options options,
        galene_config_location location, char *error, size_t capacity);
    galene_read_module read_module;
    bool (*rule)(void *context, const galene_config_field *fields, size_t count,
        const galene_config_span *pass_through, size_t pass_through_count,
        galene_config_location location, char *error, size_t capacity);
    bool (*bind_function)(void *context, galene_config_span chord, uint32_t callback_id, galene_config_binding_options options,
        galene_config_location location, char *error, size_t capacity);
    bool (*dispatch)(void *context, uint32_t action_id, galene_config_location location, char *error, size_t capacity);
    void (*log)(void *context, galene_config_span message, galene_config_location location);
    bool (*named_function)(void *context, bool is_event, galene_config_span name, uint32_t callback_id,
        galene_config_named_function_options options, galene_config_location location, char *error, size_t capacity);
    bool (*effect)(void *context, galene_config_effect_kind kind, const galene_config_span *words, size_t count,
        galene_config_location location, uint32_t *action_id, char *error, size_t capacity);
    bool (*window)(void *context, const galene_config_span *words, size_t count, uint64_t selector,
        const galene_config_field *destination, size_t destination_count, galene_config_location location,
        char *error, size_t capacity);
    bool (*mark)(void *context, galene_config_span action, galene_config_span name,
        galene_config_location location, char *error, size_t capacity);
    bool (*workspace)(void *context, const galene_config_workspace_request *request, galene_config_location location,
        char *error, size_t capacity);
    galene_config_rule_apply_callback rule_apply;
    bool (*dwindle)(void *context, const galene_config_dwindle_tree *tree, galene_config_location location, char *error,
        size_t capacity);
    bool (*mode)(void *context, galene_config_span name, bool one_shot, galene_config_location location,
        uint32_t *action_id, char *error, size_t capacity);
    galene_config_store_callbacks store;
    galene_config_launch_capture_callback launch_capture;
    galene_config_batch_callback batch;
    galene_config_placement_callback placement;
} galene_config_callbacks;

typedef struct galene_config_stats {
    size_t peak_bytes;
    galene_config_location location;
    uint32_t module_executions;
    uint32_t cancelled_timers;
    uint32_t created_timers;
    uint32_t rearmed_timers;
    uint64_t allocations;
    bool store_used;
    bool launches_staged;
} galene_config_stats;

galene_status galene_config_evaluate(const char *chunk_name, galene_config_span source,
    size_t heap_limit, uint64_t cpu_budget_ns, const galene_config_callbacks *callbacks,
    void *context, galene_config_stats *stats, char *error, size_t error_capacity) GALENE_NOEXCEPT;
galene_status galene_config_load(const char *chunk_name, galene_config_span source,
    size_t heap_limit, uint64_t cpu_budget_ns, const galene_config_callbacks *callbacks,
    void *context, galene_config_stats *stats, char *error, size_t error_capacity, galene_config_vm **resident) GALENE_NOEXCEPT;
galene_status galene_config_invoke(galene_config_vm *resident, uint32_t callback_id, galene_config_trigger trigger,
    uint64_t cpu_budget_ns, void *context, galene_config_stats *stats, char *error, size_t error_capacity) GALENE_NOEXCEPT;
galene_status galene_config_invoke_launch_result(galene_config_vm *resident, uint32_t callback_id, galene_config_trigger trigger,
    const galene_config_launch_result *result, uint64_t cpu_budget_ns, void *context, galene_config_stats *stats,
    char *error, size_t error_capacity) GALENE_NOEXCEPT;
bool galene_config_has_launches(const galene_config_vm *resident) GALENE_NOEXCEPT;
void galene_config_finish_launches(galene_config_vm *resident, bool commit) GALENE_NOEXCEPT;
void galene_config_release_launch(galene_config_vm *resident, uint32_t callback_id) GALENE_NOEXCEPT;
void galene_config_clear_launches(galene_config_vm *resident) GALENE_NOEXCEPT;
void galene_config_destroy(galene_config_vm *resident) GALENE_NOEXCEPT;
const galene_config_timer *galene_config_timer_at(const galene_config_vm *resident, uint32_t slot) GALENE_NOEXCEPT;
double galene_config_timer_rearm(const galene_config_vm *resident, uint32_t slot) GALENE_NOEXCEPT;
void galene_config_finish_timers(galene_config_vm *resident, uint32_t mask, bool commit) GALENE_NOEXCEPT;
void galene_config_release_timer(galene_config_vm *resident, uint32_t callback_id) GALENE_NOEXCEPT;
uint64_t galene_config_live_vm_count(void) GALENE_NOEXCEPT;
uint64_t galene_config_vm_entry_count(void) GALENE_NOEXCEPT;

#ifdef __cplusplus
}
#endif

#endif
