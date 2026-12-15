# CattleIron changelog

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
