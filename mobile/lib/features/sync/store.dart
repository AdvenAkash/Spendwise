import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:uuid/uuid.dart';
import '../../core/database/database.dart';
import '../../core/database/sync_schema.dart';

typedef Json = Map<String, dynamic>;

const _fields = {
  'accounts':
      'name account_type currency opening_balance_minor icon color is_archived',
  'categories': 'name transaction_type icon color sort_order is_archived',
  'recurring_rules':
      'account_id category_id currency amount_minor transaction_type frequency start_date next_due_date end_date is_active reminder',
  'budgets':
      'amount_minor currency category_id period_start period_end thresholds',
  'transactions':
      'account_id destination_account_id category_id transaction_type amount_minor currency title notes transaction_date payment_method recurring_rule_id occurrence_date',
};
const _refs = {
  'account_id': 'accounts',
  'destination_account_id': 'accounts',
  'category_id': 'categories',
  'recurring_rule_id': 'recurring_rules',
};
const _flags = {'is_archived', 'is_active', 'reminder'};
const _dates = {'transaction_date', 'created_at', 'updated_at', 'deleted_at'};

class SyncStore {
  SyncStore(this.db);
  final AppDatabase db;
  Future<Json?> _one(String sql, [List<String> args = const []]) async =>
      (await db
              .customSelect(
                sql,
                variables: args.map(Variable.withString).toList(),
              )
              .getSingleOrNull())
          ?.data;
  Future<Json?> state() => _one('SELECT * FROM sync_state');
  Future<void> bind(String owner) => db.transaction(() async {
    final row = await state();
    if (row != null) {
      if (row['owner'] != owner) {
        throw const FormatException(
          'Reconnect using the original account and server.',
        );
      }
      return;
    }
    await db.customStatement(
      'INSERT INTO sync_state(singleton,owner,local_id) SELECT 1,?,profile_id FROM preferences',
      [owner],
    );
    for (final k in syncKinds) {
      final filter = k == 'transactions' ? ' AND deleted_at IS NULL' : '';
      await db.customStatement(
        "INSERT INTO sync_queue(kind,id) SELECT '$k',id FROM $k WHERE user_id=(SELECT local_id FROM sync_state)$filter",
      );
    }
  });
  Future<Json?> _version(String k, String id) =>
      _one('SELECT * FROM sync_versions WHERE kind=? AND id=?', [k, id]);
  Future<void> _remember(
    String k,
    String id,
    String remote,
    int v,
  ) => db.customStatement(
    'INSERT INTO sync_versions VALUES(?,?,?,?) ON CONFLICT(kind,id) DO UPDATE SET version=excluded.version,remote_id=excluded.remote_id',
    [k, id, remote, v],
  );
  Future<String> _local(String k, String remote) async =>
      (await _one('SELECT id FROM sync_versions WHERE kind=? AND remote_id=?', [
        k,
        remote,
      ]))?['id'] ??
      remote;

  Future<Json> _record(String k, String id) async {
    final row = (await _one(
      'SELECT * FROM $k WHERE id=? AND user_id=(SELECT local_id FROM sync_state)',
      [id],
    ))!;
    if (row['deleted_at'] != null) return {};
    final data = <String, dynamic>{};
    for (final f in _fields[k]!.split(' ')) {
      final v = row[f];
      data[f] = switch (f) {
        'thresholds' =>
          v == '' ? <int>[] : (v as String).split(',').map(int.parse).toList(),
        'transaction_date' => DateTime.fromMillisecondsSinceEpoch(
          v,
          isUtc: true,
        ).toIso8601String(),
        _ when _flags.contains(f) => v == 1,
        _ when _refs.containsKey(f) && v != null =>
          (await _version(_refs[f]!, v))?['remote_id'] ?? v,
        _ => v,
      };
    }
    if (k == 'transactions') {
      data['tags'] =
          (await db
                  .customSelect(
                    'SELECT tag FROM entry_tags WHERE transaction_id=? ORDER BY tag',
                    variables: [Variable.withString(id)],
                  )
                  .get())
              .map((r) => r.read<String>('tag'))
              .toList();
    }
    return data;
  }

  Future<List<Json>> batch({bool retries = false}) async {
    while (true) {
      final items = await _prepare(retries: retries);
      if (retries ||
          items.isNotEmpty ||
          await _one(
                'SELECT 1 FROM sync_queue WHERE conflict IS NULL LIMIT 1',
              ) ==
              null) {
        return items;
      }
    }
  }

  Future<List<Json>> _prepare({
    required bool retries,
  }) => db.transaction(() async {
    final rows = await db.customSelect(
      """SELECT * FROM sync_queue WHERE conflict IS NULL ${retries ? 'AND frozen IS NOT NULL' : ''}
 ORDER BY frozen IS NULL, CASE kind WHEN 'categories' THEN 1 WHEN 'accounts' THEN 2 WHEN 'recurring_rules' THEN 3 WHEN 'budgets' THEN 4 ELSE 5 END LIMIT 50""",
    ).get();
    final result = <Json>[];
    for (final row in rows) {
      final q = row.data;
      if (q['frozen'] != null) {
        result.add(jsonDecode(q['frozen']));
        continue;
      }
      final String k = q['kind'], id = q['id'];
      final v = await _version(k, id);
      final data = await _record(k, id);
      if (data.isEmpty && v == null) {
        await _clear(k, id);
        continue;
      }
      final item = {
        'id': id,
        'revision': q['revision'],
        'wire': {
          'operation_id': const Uuid().v4(),
          'entity_type': k,
          'entity_id': v?['remote_id'] ?? id,
          'base_version': v?['version'] ?? 0,
          'operation': data.isEmpty ? 'delete' : 'upsert',
          'data': data,
        },
      };
      await db.customStatement(
        'UPDATE sync_queue SET frozen=? WHERE kind=? AND id=?',
        [jsonEncode(item), k, id],
      );
      result.add(item);
    }
    return result;
  });
  Future<void> _clear(String k, String id) => db.customStatement(
    'DELETE FROM sync_queue WHERE kind=? AND id=?',
    [k, id],
  );
  Future<void> acknowledge(
    List<Json> items,
    List results,
  ) => db.transaction(() async {
    if (results.length != items.length) throw StateError('Incomplete response');
    for (final item in items) {
      final Json op = item['wire'];
      final String k = op['entity_type'], id = item['id'];
      final Json r = results.singleWhere(
        (r) => r['operation_id'] == op['operation_id'],
      );
      if (r['status'] == 'applied') {
        await _remember(k, id, op['entity_id'], r['version']);
        await db.customStatement(
          'DELETE FROM sync_queue WHERE kind=? AND id=? AND revision=?',
          [k, id, item['revision']],
        );
        await db.customStatement(
          'UPDATE sync_queue SET frozen=NULL WHERE kind=? AND id=?',
          [k, id],
        );
      } else {
        await db.customStatement(
          "UPDATE sync_queue SET frozen=NULL, conflict=CASE WHEN revision<>? AND ?='rejected' THEN NULL ELSE ? END WHERE kind=? AND id=?",
          [item['revision'], r['status'], jsonEncode(r), k, id],
        );
      }
    }
  });

  // A second device can already have presets, a monthly budget or a confirmed occurrence.
  Future<String?> _match(String k, Json p) async {
    final fields = switch (k) {
      'categories' => ['name', 'transaction_type'],
      'budgets' => ['currency', 'period_start', 'category_id'],
      'transactions' when p['recurring_rule_id'] != null => [
        'recurring_rule_id',
        'occurrence_date',
      ],
      _ => <String>[],
    };
    if (fields.isEmpty) return null;
    final args = <String>[];
    final clauses = <String>[];
    for (final f in fields) {
      final v = p[f];
      if (v == null) {
        clauses.add('$f IS NULL');
        continue;
      }
      clauses.add('$f=?');
      args.add(_refs.containsKey(f) ? await _local(_refs[f]!, v) : v);
    }
    return (await _one(
      """SELECT id FROM $k WHERE user_id=(SELECT local_id FROM sync_state) AND ${clauses.join(' AND ')}
 AND id NOT IN (SELECT id FROM sync_versions WHERE kind='$k')""",
      args,
    ))?['id'];
  }

  Future<void> _write(Json change, String id) async {
    final String k = change['entity_type'];
    final Json p = change['payload'];
    // Drift defers notifications until this transaction commits. Echoes and
    // conflict-only pages never reach this path and need no ledger rebuild.
    db.markTablesUpdated([
      db.allTables.singleWhere((table) => table.actualTableName == k),
      if (k == 'transactions') db.entryTags,
      if (k == 'budgets' && change['operation'] == 'delete') db.budgetReceipts,
    ]);
    if (change['operation'] == 'delete' && k != 'transactions') {
      if (k == 'budgets') {
        await db.customStatement(
          'DELETE FROM budget_receipts WHERE budget_id=?',
          [id],
        );
      }
      await db.customStatement(
        'DELETE FROM $k WHERE id=? AND user_id=(SELECT local_id FROM sync_state)',
        [id],
      );
      return;
    }
    final data = <String, dynamic>{
      'id': id,
      'user_id': (await state())!['local_id'],
    };
    for (final f in [
      ..._fields[k]!.split(' '),
      'created_at',
      'updated_at',
      if (k == 'transactions') 'deleted_at',
    ]) {
      final v = p[f];
      data[f] = switch (f) {
        _ when v == null => null,
        _ when _dates.contains(f) => DateTime.parse(v).millisecondsSinceEpoch,
        _ when _flags.contains(f) => v == true ? 1 : 0,
        _ when _refs.containsKey(f) => await _local(_refs[f]!, v),
        'thresholds' => (v as List).join(','),
        _ => v,
      };
    }
    final updates = [
      for (final f in data.keys.skip(2)) '$f=excluded.$f',
      if (k == 'transactions') 'version=version+1',
    ];
    await db.customStatement(
      "INSERT INTO $k(${data.keys.join(',')}) VALUES(${List.filled(data.length, '?').join(',')}) ON CONFLICT(id) DO UPDATE SET ${updates.join(',')} WHERE user_id=excluded.user_id",
      data.values.toList(),
    );
    if (k == 'transactions') {
      await db.customStatement(
        'DELETE FROM entry_tags WHERE transaction_id=?',
        [id],
      );
      for (final tag in p['tags']) {
        await db.customStatement('INSERT INTO entry_tags VALUES(?,?)', [
          id,
          tag,
        ]);
      }
    }
  }

  Future<void> _incoming(Future<void> Function() fn) async {
    await db.transaction(() async {
      await db.customStatement('UPDATE sync_state SET applying=1');
      await fn();
      await db.customStatement('UPDATE sync_state SET applying=0');
    });
  }

  Future<void> receive(Json page) => _incoming(() async {
    for (final Json c in page['changes']) {
      final String k = c['entity_type'];
      if (!syncKinds.contains(k)) throw StateError('Unsupported record');
      final String remote = c['entity_id'];
      var id = await _local(k, remote);
      var v = await _version(k, id);
      if (v == null &&
          await _one('SELECT id FROM $k WHERE id=?', [id]) == null) {
        id = await _match(k, c['payload']) ?? id;
        v = await _version(k, id);
      }
      if ((v?['version'] ?? 0) >= c['entity_version']) continue;
      final pending = await _one(
        'SELECT * FROM sync_queue WHERE kind=? AND id=?',
        [k, id],
      );
      if (pending != null) {
        final data = await _record(k, id);
        final same =
            k == 'categories' &&
            mapEquals(data, {for (final f in data.keys) f: c['payload'][f]});
        if (!same) {
          await _remember(k, id, remote, v?['version'] ?? 0);
          await db.customStatement(
            'UPDATE sync_queue SET conflict=? WHERE kind=? AND id=?',
            [
              jsonEncode({'status': 'conflict', 'remote': c}),
              k,
              id,
            ],
          );
          continue;
        }
        await _clear(k, id);
      }
      await _write(c, id);
      await _remember(k, id, remote, c['entity_version']);
    }
    await db.customStatement('UPDATE sync_state SET cursor=?', [
      page['next_cursor'],
    ]);
  });
  Future<List<Json>> issues() async => [
    for (final q
        in await db
            .customSelect('SELECT * FROM sync_queue WHERE conflict IS NOT NULL')
            .get())
      {
        ...q.data,
        ...jsonDecode(q.data['conflict']),
        'device': await _record(q.data['kind'], q.data['id']),
      },
  ];
  Future<int> pending() async =>
      (await _one('SELECT count(*) AS n FROM sync_queue'))!['n'];
  Future<void> resolve(Json issue, {required bool cloud}) => _incoming(
    () async {
      final String k = issue['kind'], id = issue['id'];
      final q = await _one('SELECT * FROM sync_queue WHERE kind=? AND id=?', [
        k,
        id,
      ]);
      if (q?['revision'] != issue['revision'] ||
          q?['conflict'] != issue['conflict']) {
        throw const FormatException('This record changed. Review again.');
      }
      final Json? remote = issue['remote'];
      if (!cloud && remote?['operation'] == 'delete' && k != 'transactions') {
        // The REST API physically removes unreferenced rules and budgets.
        // Keeping the device copy creates a new cloud identity.
        await _remember(k, id, const Uuid().v4(), 0);
      } else if (remote != null) {
        await _remember(k, id, remote['entity_id'], remote['entity_version']);
        if (cloud) {
          await _write(remote, id);
          await _clear(k, id);
          return;
        }
      }
      await db.customStatement(
        'UPDATE sync_queue SET conflict=NULL,frozen=NULL WHERE kind=? AND id=?',
        [k, id],
      );
    },
  );
}
