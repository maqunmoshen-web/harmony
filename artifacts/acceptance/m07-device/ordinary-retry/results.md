# M-07 设备自动化结果

- 设备：127.0.0.1:5555
- 型号：emulator
- 系统：OpenHarmony-5.0.5.165
- 结果：FAILED
- 预期测试：17
- 实际通过：13
- 失败：4
- 未执行：0

| 测试 | 追踪 | 状态 |
| --- | --- | --- |
| SpaceStudioCore#TC001_instances_selection_and_move_are_isolated | TC-001 | PASSED |
| SpaceStudioCore#TC002_scale_limits_invalid_values_and_four_rotations | TC-002 | PASSED |
| SpaceStudioCore#TC003_five_edit_types_undo_redo_and_branch | TC-003 | PASSED |
| SpaceStudioCore#TC003_history_capacity_and_one_drag_transaction | TC-003 | PASSED |
| SpaceStudioCore#TC004_footprint_tolerance_threshold_and_unique_pairs | TC-004 | PASSED |
| SpaceStudioCore#TC005_two_templates_six_types_and_independent_catalogs | TC-005 | PASSED |
| SpaceStudioCore#TC010_unicode_names_and_saved_snapshot | TC-010 | PASSED |
| SpaceStudioRepository#TC006_real_sandbox_three_same_name_roundtrips_and_updates | TC-006 | PASSED |
| SpaceStudioRepository#TC007_real_sandbox_recovers_backup_and_preserves_corrupt_main | TC-007 | PASSED |
| SpaceStudioRepository#TC007_failed_commit_rolls_back_and_queue_accepts_retry | TC-007 | PASSED |
| SpaceStudioRepository#TC008_real_sandbox_isolates_corruption_and_protects_future_versions | TC-008 | PASSED |
| SpaceStudioFlow#TC009_real_page_drag_transform_delete_history_save | TC-009 | FAILED |
| SpaceStudioFlow#TC010_real_name_input_rejects_blank_and_31_codepoints | TC-010 | FAILED |
| SpaceStudioFlow#TC012_real_leave_continue_discard_and_save | TC-012 | FAILED |
| SpaceStudioFlow#TC012_injected_save_failure_preserves_session_on_device | TC-012 | PASSED |
| SpaceStudioPerformance#NFR003_30_items_domain_drag_and_conflict_timings | NFR-003 | PASSED |
| SpaceStudioPerformance#NFR003_real_30_item_canvas_and_pan_submission_timings | NFR-003 | FAILED |

TC-011 必须另运行 restart-recovery.mjs 的三阶段真实进程测试。

性能原始测量：

```json
[
  {
    "marker": "STUDIO_PERFORMANCE:",
    "itemCount": 30,
    "units": "milliseconds",
    "timer": "Date.now (1ms granularity; zero means below timer resolution)",
    "scope": "device runtime domain: drag snapshot/conflicts; excludes UITest IPC and display latency",
    "runTag": "m07-device-mwa2dcsw",
    "coldAddMs": 11,
    "drag": {
      "samples": 60,
      "p50Ms": 1,
      "p95Ms": 2,
      "maxMs": 2
    },
    "conflicts": {
      "samples": 60,
      "p50Ms": 1,
      "p95Ms": 2,
      "maxMs": 2
    }
  }
]
```

Use each metric.scope/timer; domain or Canvas draw timings alone do not establish display latency.
