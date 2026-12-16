# CattleIron changelog

## 0.1.5 - 2026-12-15

Added:
- CattleIronRegistry: `is_well_formed_path()`, the single implementation of the path format.

Fixed:
- CattleIronIndex: removing dead entries reports a failed removal instead of discarding it.
- CattleIronIndex: `query()` and `get_all()` no longer check their results array for null.
- CattleIronTagSet: no longer keeps its own copy of the path format check; `load_save_data()`
  calls `CattleIronRegistry.is_well_formed_path()`.

## 0.1.4 - 2026-12-15

Added:
- CattleIronTagSet: `to_save_data()`, `load_save_data()`, `to_network_data()` and
  `load_network_data()`, with path format checks, migrations, retired paths, count limits and
  the change notification order.

## 0.1.3 - 2026-12-15

Added:
- CattleIronIndex: `register()`, `unregister()`, `is_registered()`, `query()`, `count()`,
  `get_all()`, `get_entry_count()`, dead entry handling, query planning, and the internal
  `_has_entry()` and `_apply_tag_change()`.
- CattleIronTagSet: `_attach_index()`, `_detach_index()` and the index update step of the change
  notification.

## 0.1.2 - 2026-12-15

Added:
- CattleIronQuery: require_all, require_any and exclude conditions, and the internal
  condition getters and `_matches()`.

## 0.1.1 - 2026-12-15

Added:
- CattleIronTagSet: counted tags, exact and descendant checks, `has_all`, `has_any`,
  `has_none`, the `changed` signal with its busy rule, and `_get_present_tags()`.

## 0.1.0 - 2026-12-15

Added:
- CattleIronConfig and CattleIronTagLibrary resources.
- CattleIronRegistry: loading and validation of tag definitions, deterministic numbering, table
  hash, path lookups, migrations and retired paths, loading from the project settings.
