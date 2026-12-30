import json
from concurrent.futures import ThreadPoolExecutor

from integration_cases.travel_common import TravelCase, key


class BucketListTests(TravelCase):
    def setUp(self):
        super().setUp()
        self.query(f"""GRANT EXECUTE ON FUNCTION app_internal.read_bucket_list(text,jsonb),
          app_internal.write_bucket_list(text,uuid,jsonb) TO {self.role}""")

    def change(self, op, who='a', cmd=None, **fields):
        data = json.dumps(dict(op=op, **fields)).replace("'", "''")
        return self.query(
            f"SET ROLE {self.role}; SELECT app_internal.write_bucket_list(repeat('{who}',64),'{cmd or key()}','{data}')"
        )

    def items(self, who='a', **fields):
        data = json.dumps(fields).replace("'", "''")
        return json.loads(self.query(
            f"SET ROLE {self.role}; SELECT app_internal.read_bucket_list(repeat('{who}',64),'{data}')"
        ))

    def item(self, target, who='a'):
        return self.items(who, id=target)[0]

    def action(self, op, resource, who='a', **fields):
        return self.change(op, who, id=resource, version=self.item(resource, who)['version'], **fields)

    def share(self, target, role='editor'):
        self.action('grant', target, role=role, recipient=self.b, space=self.space)

    def test_m06_wish_roles_replay_and_frozen(self):
        self.deny(self.change, 'create', title='  ', kind='wish')
        cmd = key()
        wish = self.change('create', cmd=cmd, kind='wish', title='Aurora')
        self.assertEqual(wish, self.change('create', cmd=cmd, kind='wish', title='Aurora'))
        self.deny(self.change, 'create', cmd=cmd, kind='wish', title='Another')
        self.assertIsNone(self.item(wish)['fulfilledDate'])
        self.assertEqual(self.item(wish)['status'], 'wishlisted')
        self.assertEqual(self.items('b'), [])
        self.deny(self.item, wish, 'b')
        self.share(wish, 'viewer')
        self.assertEqual(self.item(wish, 'b')['role'], 'viewer')
        self.deny(self.action, 'edit', wish, 'b', title='No')
        self.action('revoke', wish, grant=self.item(wish)['grant']['id'])
        self.share(wish)
        self.action('edit', wish, 'b', title='Seen', status='fulfilled', tags=['sky','sky'])
        self.assertEqual(self.item(wish)['tags'], ['sky'])
        self.assertEqual(self.item(wish)['status'], 'fulfilled')
        self.deny(self.action, 'trash', wish, 'b')
        stale = self.item(wish, 'b')['version']
        self.action('revoke', wish, grant=self.item(wish)['grant']['id'])
        self.deny(self.change, 'edit', 'b', id=wish, version=stale, title='Revoked')
        self.action('archive', wish)
        self.deny(self.action, 'edit', wish, title='Archived')
        self.action('unarchive', wish)
        self.share(wish)
        version = self.item(wish)['version']
        self.query(f"""BEGIN;
          INSERT INTO account_platform.space_disconnects(space_id,initiated_by) VALUES ('{self.space}','{self.a}');
          UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{self.space}';
          UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{self.space}';
          COMMIT;""")
        for who in ('a', 'b'):
            self.deny(self.change, 'edit', who, id=wish, version=version, title='Frozen')

    def test_m06_collection_visibility_order_and_concurrency(self):
        first, second = [self.change('create', kind='collection', title=n) for n in ('A','B')]
        private, x, y = [self.change('create', kind='wish', title=n) for n in ('Hidden','X','Y')]
        for target in (first, x, y):
            self.share(target)
        before = self.item(first, 'b')
        for target in (first, second):
            self.action('add', target, wishes=[private])
        self.assertEqual(self.item(first, 'b'), before)
        self.assertNotIn(private, json.dumps(self.items('b')))
        self.deny(self.action, 'add', first, 'b', wishes=[private])
        with ThreadPoolExecutor(2) as pool:
            jobs = [pool.submit(self.change, 'add', who, id=first, wishes=[wish]) for who, wish in [('a',x),('b',y)]]
            for job in jobs:
                self.assertEqual(job.result(), first)
        self.action('add', first, wishes=[x])
        visible = self.item(first, 'b')['members']
        self.assertCountEqual(visible,[x,y])
        self.action('swap', first, 'b', wishes=[x], swap=y)
        self.assertEqual(self.item(first, 'b')['members'], visible[::-1])
        self.action('remove', first, wishes=[private])
        self.assertEqual(self.item(second)['members'], [private])
        self.action('trash', second)
        self.assertEqual(self.item(private)['title'], 'Hidden')
        self.action('restore', second)
        self.assertEqual(self.item(second)['members'], [private])


    def test_m06_conversion_atomic_access(self):
        wish = self.change('create', kind='wish', title='Sky')
        self.share(wish)
        source = self.item(wish)
        data = dict(wish=wish, wishVersion=source['version'], title='Watch', method='numeric')
        self.deny(self.change,'goal.create', **data, plan=True, activate=True)
        self.assertEqual(self.item(wish), source)
        self.assertEqual(len(self.items()), 1)
        cmd = key()
        goal = self.change('goal.create', cmd=cmd, **data)
        self.assertEqual(goal, self.change('goal.create', cmd=cmd, **data))
        self.assertEqual(self.item(wish), source)
        self.assertEqual(self.item(goal)['sourceIds'], [wish])
        self.deny(self.item,goal,'b')
        self.deny(self.change,'goal.create', **data)
        second = self.change('goal.create', **data, another=True, plan=True)
        self.assertNotEqual(goal,second)
        self.assertEqual(self.item(wish)['status'],'planned')
        self.share(goal)
        self.action('revoke', wish, grant=source['grant']['id'])
        self.assertNotIn(wish,json.dumps(self.item(goal,'b')))
        self.deny(self.change,'goal.create','b', **data, another=True)
        self.action('trash',wish)
        self.assertEqual(self.item(goal)['sourceIds'],[])

    def test_m06_goal_lifecycle_and_progress(self):
        draft = dict(title='Đọc',method='numeric',unit='cuốn')
        goal = self.change('goal.create', **draft)
        self.assertIsNone(self.item(goal)['goal']['current_value'])
        for target, current in [(0,0),(12,None),(12,'2')]:
            self.deny(self.action,'goal.edit',goal,**draft,activate=True,target=target,current=current,acceptChange=True)
        self.action('goal.edit',goal,**draft,activate=True,target=12,current=0,acceptChange=True)
        self.share(goal)
        prev = self.item(goal)['version']
        self.action('goal.progress',goal,'b',current=14)
        self.assertEqual(self.item(goal)['goal']['current_value'],14)
        self.deny(self.change,'goal.edit','b',id=goal,version=prev,**draft,target=20,acceptChange=True)
        self.action('goal.progress',goal,current=7,reason='Correction')
        history = self.item(goal)['history'][0]
        self.assertEqual(history['details']['old']['current_value'],14)
        self.assertEqual(history['details']['new']['current_value'],7)
        self.action('goal.pause',goal)
        self.deny(self.action,'goal.progress',goal,current=3)
        self.action('goal.resume',goal)
        self.deny(self.action,'goal.edit',goal,**draft,target=20)
        self.action('goal.edit',goal,**draft,target=20,acceptChange=True,deadline='2026-01-10')
        g = self.item(goal)['goal']
        self.assertEqual((g['current_value'],g['target'],g['definition'],g['deadline_date']),(7,20,3,'2026-01-10'))
        self.action('goal.cancel',goal)
        self.deny(self.action,'goal.resume',goal)
        self.deny(self.action,'edit',goal,title='Wrong API')
        for method in ['outcome','linked']:
            self.deny(self.change,'goal.create',title='Invalid',method=method,activate=True)
        outcome = self.change('goal.create',method='outcome',title='See sky',criteria='See',activate=True)
        self.action('goal.progress',outcome,met=True)
        self.assertEqual(self.item(outcome)['goal']['state'],'active')
        linked = self.change('goal.create',method='linked',metric='visits',target=2,title='Café',activate=True)
        self.deny(self.action,'goal.progress',linked,current=2)
        self.assertEqual(self.item(linked)['goal']['linked']['value'],0)

    def _goal_tasks(self, goal, who='a'):
        return self.item(goal, who)['goal']['tasks']

    def _task_by_title(self, goal, title, who='a'):
        return next(t for t in self._goal_tasks(goal, who) if t['title'] == title)

    def test_m06_work_milestones_tasks_concurrency_acl(self):
        goal = self.change(
            'goal.create', title='Chuẩn bị', method='checklist',
            criteria='Xong việc', activate=True)
        self.share(goal, 'editor')
        self.action('milestone.create', goal, title='Mốc 1', criteria='Đủ', due='2026-05-01')
        self.action('milestone.create', goal, title='Mốc 2')
        milestones = self.item(goal)['goal']['milestones']
        m1, m2 = [m['id'] for m in milestones]
        self.assertCountEqual(self.item(goal)['sourceIds'], [])
        self.assertEqual(self.item(goal)['goal']['checklist']['eligible'], 0)
        self.assertIsNone(self.item(goal)['goal']['checklist']['label'])
        self.assertFalse(self.item(goal)['goal']['ready'])
        self.action('task.create', goal, title='Việc mốc', milestone=m1, assignees=[self.b])
        self.action('task.create', goal, 'b', title='Việc trực tiếp')
        self.assertEqual(len(self._goal_tasks(goal)), 2)
        assigned = self._task_by_title(goal, 'Việc mốc')
        self.assertEqual(assigned['assignees'][0]['id'], self.b)
        self.assertFalse(assigned['assignedToMe'])
        self.assertTrue(self._task_by_title(goal, 'Việc mốc', 'b')['assignedToMe'])
        self.assertEqual(assigned['status'], 'todo')
        self.assertEqual(assigned['completedAt'], None)

        # Two independent concurrent task additions both persist with stable IDs.
        with ThreadPoolExecutor(2) as pool:
            jobs = [pool.submit(self.action, 'task.create', goal, who, title=title)
                    for who, title in [('a', 'Song song A'), ('b', 'Song song B')]]
            for job in jobs:
                self.assertEqual(job.result(), goal)
        titles = [t['title'] for t in self._goal_tasks(goal)]
        self.assertCountEqual(titles, ['Việc mốc', 'Việc trực tiếp', 'Song song A', 'Song song B'])
        self.assertEqual(len({t['id'] for t in self._goal_tasks(goal)}), 4)

        # Reorder direct tasks preserves IDs, state and writes history.
        direct = sorted([t for t in self._goal_tasks(goal) if not t['milestoneId']], key=lambda t: t['position'])
        ids_before = [t['id'] for t in direct]
        self.action('task.reorder', goal, milestone=None, ids=ids_before[::-1])
        direct_after = sorted([t for t in self._goal_tasks(goal) if not t['milestoneId']], key=lambda t: t['position'])
        self.assertEqual([t['id'] for t in direct_after], ids_before[::-1])
        self.assertCountEqual([t['id'] for t in direct_after], ids_before)
        self.assertEqual(self.item(goal)['history'][0]['action'], 'task.reorder')
        self.deny(self.action, 'task.reorder', goal, milestone=None, ids=ids_before[:2])

        # Milestone reorder keeps IDs and writes history.
        mid_before = [m['id'] for m in sorted(self.item(goal)['goal']['milestones'], key=lambda m: m['position'])]
        self.action('milestone.reorder', goal, ids=mid_before[::-1])
        mid_after = [m['id'] for m in sorted(self.item(goal)['goal']['milestones'], key=lambda m: m['position'])]
        self.assertEqual(mid_after, mid_before[::-1])
        self.deny(self.action, 'milestone.reorder', goal, ids=mid_before[:1])

        # Concurrent edits of the same Task field detect a stale resource version.
        stale = self.item(goal)
        self.action('task.edit', goal, task=assigned['id'], title='Đổi tên A')
        self.deny(self.change, 'task.edit', 'b', id=goal, version=stale['version'],
                  task=assigned['id'], title='Đổi tên B')
        self.assertEqual(self._task_by_title(goal, 'Đổi tên A')['id'], assigned['id'])

        # Assignee can mark In Progress/Done and Undo Done with history.
        self.action('task.status', goal, 'b', task=assigned['id'], status='in_progress')
        self.action('task.status', goal, 'b', task=assigned['id'], status='done')
        done = self._task_by_title(goal, 'Đổi tên A')
        self.assertEqual(done['completedBy'], self.b)
        self.assertEqual(self.item(goal)['history'][0]['action'], 'task.status')
        self.action('task.status', goal, 'b', task=assigned['id'], status='todo', reason='Hoàn tác')
        undone = self._task_by_title(goal, 'Đổi tên A')
        self.assertIsNone(undone['completedAt'])
        self.assertEqual(self.item(goal)['history'][0]['details']['old']['status'], 'done')
        self.assertEqual(self.item(goal)['goal']['state'], 'active')

        # Checklist counts cancelled excluded, skipped counted unless out-of-scope.
        other = self._task_by_title(goal, 'Việc trực tiếp')
        self.action('task.status', goal, task=other['id'], status='skipped')
        c = self.item(goal)['goal']['checklist']
        self.assertEqual((c['eligible'], c['skipped'], c['done']), (4, 1, 0))
        self.action('task.status', goal, task=other['id'], status='cancelled')
        self.assertEqual(self.item(goal)['goal']['checklist']['eligible'], 3)
        self.action('task.status', goal, task=other['id'], status='in_progress')
        self.action('task.status', goal, task=other['id'], status='skipped', outOfScope=True)
        c = self.item(goal)['goal']['checklist']
        self.assertEqual((c['eligible'], c['outOfScope'], c['skipped']), (3, 1, 1))
        # Completed tasks do not auto-complete the checklist Goal.
        self.action('task.status', goal, task=assigned['id'], status='done')
        self.action('task.create', goal, title='Việc phát sinh')
        self.assertFalse(self.item(goal)['goal']['ready'])
        for task in self._goal_tasks(goal):
            if task['status'] == 'todo':
                self.action('task.status', goal, task=task['id'], status='done')
        self.assertTrue(self.item(goal)['goal']['ready'])
        self.assertEqual(self.item(goal)['goal']['state'], 'active')

        # Deleting a milestone with tasks requires an explicit disposition.
        self.deny(self.action, 'milestone.delete', goal, milestone=m1)
        self.action('milestone.delete', goal, milestone=m1, taskAction='move', moveTo=m2)
        moved = self._task_by_title(goal, 'Đổi tên A')
        self.assertEqual((moved['id'], moved['milestoneId']), (assigned['id'], m2))
        self.assertEqual(self.item(goal)['goal']['milestones'][0]['id'], m2)
        self.action('task.create', goal, title='Việc M2', milestone=m2)
        self.action('milestone.delete', goal, milestone=m2, taskAction='detach')
        detached = self._task_by_title(goal, 'Đổi tên A')
        self.assertEqual(detached['id'], assigned['id'])
        self.assertIsNone(detached['milestoneId'])

        # ACL: viewer/contributor scope, revoke and disconnect block writes.
        viewer_goal = self.change('goal.create', title='Quyền', method='checklist', criteria='Xong', activate=True)
        viewer_m = self.action('milestone.create', viewer_goal, title='M')
        self.share(viewer_goal, 'viewer')
        self.deny(self.change, 'task.create', 'b', id=viewer_goal, title='Không được')
        self.deny(self.change, 'milestone.create', 'b', id=viewer_goal, title='Không được')
        self.assertEqual(self.item(viewer_goal, 'b')['role'], 'viewer')
        self.action('revoke', viewer_goal, grant=self.item(viewer_goal)['grant']['id'])
        self.share(viewer_goal, 'contributor')
        contributor_task = self.action('task.create', viewer_goal, title='Được giao')
        tid = self._task_by_title(viewer_goal, 'Được giao')['id']
        self.assertEqual(self.item(viewer_goal, 'b')['role'], 'contributor')
        self.deny(self.action, 'task.status', viewer_goal, 'b', task=tid, status='done')
        self.action('task.edit', viewer_goal, task=tid, assignees=[self.b])
        self.action('task.status', viewer_goal, 'b', task=tid, status='in_progress')
        self.deny(self.action, 'goal.edit', viewer_goal, 'b', method='checklist', title='No')
        self.deny(self.action, 'task.status', viewer_goal, 'b', task=tid, status='skipped', outOfScope=True)
        self.deny(self.change, 'task.edit', 'b', id=viewer_goal, task=tid, title='Sửa')
        self.deny(self.change, 'milestone.create', 'b', id=viewer_goal, title='Mới')
        self.deny(self.change, 'achievement.create', 'b', id=viewer_goal, achievedOn='2026-01-02')
        self.action('revoke', viewer_goal, grant=self.item(viewer_goal)['grant']['id'])
        self.share(viewer_goal, 'editor')
        self.action('task.edit', viewer_goal, task=tid, assignees=[self.b])
        self.action('task.status', viewer_goal, 'b', task=tid, status='done')
        self.deny(self.action, 'trash', viewer_goal, 'b')
        self.action('revoke', viewer_goal, grant=self.item(viewer_goal)['grant']['id'])
        self.deny(self.change, 'task.status', 'b', id=viewer_goal, task=tid, status='todo')
        self.share(viewer_goal, 'editor')
        self.query(f"""BEGIN;
          INSERT INTO account_platform.space_disconnects(space_id,initiated_by) VALUES ('{self.space}','{self.a}');
          UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id='{self.space}';
          UPDATE account_platform.couple_spaces SET state='frozen' WHERE id='{self.space}';
          COMMIT;""")
        for who in ('a', 'b'):
            self.deny(self.change, 'task.create', who, id=viewer_goal, title='Frozen')
        self.deny(self.change, 'task.create', 'a', id=key(), title='Không có')

    def test_m06_assignment_notifications_acl_and_preferences(self):
        goal = self.change('goal.create', title='Private goal', method='checklist',
                           criteria='Ready', activate=True)

        def notices(expected):
            rows = self.query("""SELECT coalesce(jsonb_agg(n),'[]')
                FROM app_internal.read_notifications(repeat('b',64)) n WHERE source_module='M06'""")
            self.assertEqual(len(json.loads(rows)), expected)
            self.assertEqual(self.query("SELECT app_internal.unread_notification_count(repeat('b',64))"),
                             str(baseline + expected))
            self.assertNotIn('Private', rows)
            return json.loads(rows)

        baseline = int(self.query("SELECT app_internal.unread_notification_count(repeat('b',64))"))
        self.share(goal, 'viewer')
        self.deny(self.action, 'task.create', goal, title='Private task', assignees=[self.b])
        notices(0)
        self.action('revoke', goal, grant=self.item(goal)['grant']['id'])
        self.share(goal, 'contributor')
        self.action('task.create', goal, title='Private task', assignees=[self.a, self.b])
        task = self._task_by_title(goal, 'Private task')['id']
        notice = notices(1)[0]
        self.assertEqual((notice['source_id'], notice['link_href']), (goal, '/bucket-list'))
        self.assertEqual(self.query("""SELECT count(*) FROM app_internal.read_notifications(repeat('a',64))
            WHERE source_module='M06'"""), '0')
        self.action('task.edit', goal, task=task, assignees=[self.b])
        self.assertEqual(notices(1)[0]['id'], notice['id'])
        self.action('task.edit', goal, task=task, assignees=[])
        notices(0)
        self.action('task.edit', goal, task=task, assignees=[self.b])
        notices(1)
        self.action('revoke', goal, grant=self.item(goal)['grant']['id'])
        notices(0)
        self.share(goal, 'editor')
        notices(0)
        self.query(f"""INSERT INTO account_platform.notification_preferences(account_id,enabled)
            VALUES('{self.b}',false) ON CONFLICT(account_id) DO UPDATE SET enabled=false""")
        self.action('task.create', goal, title='Private muted', assignees=[self.b])
        notices(0)
        self.query(f"""UPDATE account_platform.notification_preferences
            SET enabled=true,type_preferences='{{"space":false}}' WHERE account_id='{self.b}'""")
        self.action('task.create', goal, title='Private muted type', assignees=[self.b])
        notices(0)

    def test_m06_confirmation_achievement_reopen(self):
        goal = self.change(
            'goal.create', title='Chạy bộ', method='checklist', criteria='Hoàn thành',
            confirmationMode='owner', activate=True)
        self.share(goal, 'editor')
        self.action('task.create', goal, title='Một', assignees=[self.b])
        self.action('task.create', goal, title='Hai')
        self.assertFalse(self.item(goal)['goal']['ready'])
        for task in self._goal_tasks(goal):
            self.action('task.status', goal, 'b', task=task['id'], status='done')
        self.assertTrue(self.item(goal)['goal']['ready'])
        self.assertEqual(self.item(goal)['goal']['state'], 'active')
        self.deny(self.action, 'goal.confirm', goal, 'b')
        self.action('goal.confirm', goal)
        done = self.item(goal)
        self.assertEqual(done['goal']['state'], 'completed')
        self.assertEqual(done['goal']['completion_actor'], self.a)
        self.assertEqual(done['goal']['completed_definition'], 1)
        self.assertEqual(done['goal']['confirmations'][0]['role'], 'owner')
        self.assertEqual(len(done['goal']['confirmations']), 1)
        self.deny(self.action, 'goal.progress', goal, current=1)
        self.deny(self.action, 'goal.confirm', goal, 'b')

        # Achievement provenance keeps definition, confirmations and date.
        self.deny(self.action, 'achievement.create', goal, achievedOn='bad')
        created = self.action('achievement.create', goal, achievedOn='2026-03-02',
                              title='Chạy xong', note='Tốt')
        ach = self.item(goal)['achievements'][0]
        self.assertEqual((ach['title'], ach['achievedOn'], ach['goalDefinition'], ach['method']),
                         ('Chạy xong', '2026-03-02', 1, 'checklist'))
        self.assertEqual(ach['condition']['definition'], 1)
        self.assertEqual(len(ach['condition']['confirmations']), 1)
        job = self.change('export.create', scope='all', confirmed=True)
        for exported in (self.items(view='export_direct', id=goal), self.items(view='export_read', job=job)):
            encoded = json.dumps(exported)
            for identifier in (self.a, self.b):
                self.assertNotIn(identifier, encoded)
            self.assertIn(ach['id'], encoded)
            self.assertIn(done['goal']['tasks'][0]['id'], encoded)
        # Reopen preserves old achievement and confirmations with new definition.
        self.deny(self.action, 'goal.reopen', goal, 'b', target=5)
        self.action('goal.reopen', goal, criteria='Hoàn thành lần hai', reason='Mở lại')
        reopened = self.item(goal)
        self.assertEqual(reopened['goal']['state'], 'active')
        self.assertEqual(reopened['goal']['definition'], 2)
        self.assertEqual(reopened['goal']['confirmations'], [])
        self.assertEqual(len(reopened['achievements']), 1)
        self.assertEqual(reopened['achievements'][0]['goalDefinition'], 1)
        self.assertEqual(reopened['history'][0]['action'], 'goal.reopen')
        self.deny(self.action, 'achievement.create', goal, achievedOn='2026-03-03', title='Sớm')

        # Both mode requires separate A/B confirmation bound to current version.
        both = self.change('goal.create', title='Cùng xem', method='outcome', criteria='Thấy',
                           confirmationMode='both', activate=True)
        self.share(both, 'editor')
        self.action('goal.progress', both, 'b', met=True)
        self.assertTrue(self.item(both)['goal']['ready'])
        self.action('goal.confirm', both)
        mid = self.item(both)['goal']
        self.assertEqual(mid['state'], 'active')
        self.assertEqual(len(mid['confirmations']), 1)
        # Definition change invalidates the old A confirmation for completion.
        self.action('goal.edit', both, title='Cùng xem', method='outcome',
                    criteria='Thấy rõ hơn', confirmationMode='both', acceptChange=True)
        self.assertEqual(self.item(both)['goal']['definition'], 2)
        self.assertEqual(self.item(both)['goal']['ready'], False)
        self.action('goal.progress', both, met=True)
        self.action('goal.confirm', both)
        self.assertEqual(self.item(both)['goal']['state'], 'active')
        self.action('goal.confirm', both, 'b')
        finished = self.item(both)['goal']
        self.assertEqual(finished['state'], 'completed')
        self.assertEqual(len(finished['confirmations']), 2)
        self.assertEqual({c['role'] for c in finished['confirmations']}, {'owner', 'partner'})
        self.assertEqual(self.item(both)['history'][0]['action'], 'goal.confirm')

        # Wish fulfilled creates/keeps independent achievements; delete only removes achievement.
        wish = self.change('create', kind='wish', title='Ngắm núi')
        self.deny(self.action, 'achievement.create', wish, achievedOn='2026-03-02')
        self.action('edit', wish, title='Ngắm núi', status='fulfilled',
                    fulfilledDate='2026-03-01', fulfillmentNote='Đã đi')
        self.action('achievement.create', wish, achievedOn='2026-03-02', title='Đã ngắm núi')
        wa = self.item(wish)['achievements'][0]
        self.assertIsNone(wa['goalDefinition'])
        self.action('achievement.delete', wish, achievement=wa['id'])
        self.assertEqual(self.item(wish)['achievements'], [])
        self.assertEqual(self.item(wish)['status'], 'fulfilled')
        # Trash goal keeps source wish and achievement; other resources unaffected.
        self.action('goal.confirm', goal)
        self.action('achievement.create', goal, achievedOn='2026-03-05', title='Lần hai')
        self.action('trash', goal)
        self.assertEqual(self.item(wish)['status'], 'fulfilled')

    def test_m06_linked_place_visits_and_trip(self):
        places = [self.place_write('place', name=name, categories=['cafe'], tags=[], details={})
                  for name in ('P1', 'P2')]
        visits = [self.place_write('visit', place=p, date='2026-12-01') for p in places + places[:1]]
        self.place_write('visit', place=places[1], date='2025-12-01')
        fields = dict(title='Nguồn', method='linked', target=3, activate=True)
        period = {'from': '2026-01-01', 'until': '2026-12-31'}
        distinct, total = [self.change('goal.create', **fields, **period, metric=metric)
                           for metric in ('places', 'visits')]
        def value(target):
            return self.item(target)['goal']['linked']['value']
        self.assertEqual((value(distinct), value(total)), (2, 3))
        self.place_write('visit.delete', id=visits[2], version=1, confirmed=True)
        self.assertEqual((value(distinct), value(total)), (2, 2))
        self.deny(self.action, 'goal.confirm', total)
        self.action('goal.edit', total, **fields, metric='visits', participant='owner',
                    sourceId=places[0], acceptChange=True)
        self.assertEqual(value(total), 1)
        self.share(total)
        self.assertTrue(self.item(total, 'b')['goal']['linked']['unavailable'])
        self.assertNotIn(places[0], json.dumps(self.item(total, 'b')))
        self.assertEqual(self.items('b', view='sources', kind='place'), [])
        self.deny(self.change, 'goal.create', 'b', **fields, metric='places', sourceId=places[0])
        self.place_write('place.trash', id=places[0], version=1, confirmed=True)
        self.assertNotIn('value', self.item(total)['goal']['linked'])
        self.assertEqual(value(distinct), 1)

        trip = self.write('trip.create', title='Hidden journey', status='planning',
                          dateCertainty='confirmed', startDate='2026-01-01', endDate='2026-01-02')
        self.deny(self.change, 'goal.create', **fields, metric='trip')
        self.deny(self.change, 'goal.create', **fields, metric='trip', sourceId=places[1])
        goal = self.change('goal.create', **fields, metric='trip', sourceId=trip)
        self.assertEqual(value(goal), 0)
        self.write('trip.status', id=trip, version=1, status='completed', confirmed=True)
        self.assertEqual(value(goal), 1)
        self.assertEqual(self.item(goal)['goal']['state'], 'active')
        self.share(goal)
        unavailable = self.item(goal, 'b')
        self.assertFalse(unavailable['goal']['ready'])
        self.assertNotIn(trip, json.dumps(unavailable))
        self.assertNotIn('Hidden journey', json.dumps(unavailable))
        edit = dict(title='New title', method='linked', metric='trip')
        self.deny(self.action, 'goal.edit', goal, 'b', **edit, sourceId=trip)
        self.deny(self.action, 'goal.edit', goal, 'b', **edit, criteria='New', acceptChange=True)
        self.action('goal.edit', goal, 'b', **edit)
        self.assertNotIn(trip, json.dumps(self.item(goal, 'b')))
        self.assertEqual(self.item(goal)['goal']['linked']['id'], trip)
        self.deny(self.action, 'goal.confirm', goal, 'b')
        self.action('goal.confirm', goal)
        self.assertEqual(self.item(goal)['goal']['state'], 'completed')

    def test_m06_calendar_deadline_sync_and_unlink(self):
        fields = dict(method='outcome', title='Private target', criteria='Ready',
                      activate=True, deadline='2027-01-01')
        goal = self.change('goal.create', **fields)
        cmd = key()
        def link():
            return self.item(goal)['calendar'][goal]
        def edit(day):
            self.action('goal.edit', goal, **{**fields, 'deadline': day})
        for _ in range(2):
            self.change('calendar.add', cmd=cmd, id=goal, version=1)
        event = link()['id']
        self.deny(self.action, 'calendar.add', goal)
        for day in ['2027-01-02', '2027-01-03']:
            edit(day)
            self.assertEqual((link()['id'], link()['date'], link()['state']), (event, day, 'synced'))
        self.assertEqual(self.query(f"SELECT count(*) FROM couple_calendar.events WHERE owner_id='{self.a}'"), '1')
        self.share(goal)
        self.assertNotIn(event, json.dumps(self.item(goal, 'b')))
        self.deny(self.action, 'calendar.unlink', goal, 'b')
        self.query(f"""SELECT app_internal.edit_calendar_event(repeat('a',64),'{key()}','{event}',3,
          'Renamed','personal',NULL,true,'2027-02-01'::date,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,'{{}}'::jsonb)""")
        self.assertEqual(link()['state'], 'conflict')
        edit('2027-01-04')
        self.assertEqual(link()['state'], 'pending')
        self.assertEqual(link()['date'], '2027-02-01')
        self.deny(self.action, 'calendar.retry', goal, eventVersion=3)
        self.action('calendar.retry', goal, eventVersion=4)
        self.assertEqual(link()['date'], '2027-01-04')
        self.assertEqual(self.query(f"SELECT title FROM couple_calendar.events WHERE id='{event}'"), 'Renamed')
        self.action('milestone.create', goal, title='Mốc', due='2027-01-01')
        mid = self.item(goal)['goal']['milestones'][0]['id']
        self.action('calendar.add', goal, milestone=mid)
        self.action('milestone.edit', goal, milestone=mid, title='Mốc', due='2027-01-02')
        self.assertEqual(self.item(goal)['calendar'][mid]['date'], '2027-01-02')
        self.action('calendar.unlink', goal, milestone=mid)
        self.assertEqual(self.query(f"SELECT count(*) FROM couple_calendar.events WHERE owner_id='{self.a}'"), '2')
        self.query(f"SELECT app_internal.trash_calendar_event(repeat('a',64),'{key()}','{event}',5,'event',true)")
        self.assertEqual(link(), {'state':'unavailable'})
        self.assertEqual(self.item(goal)['goal']['deadline_date'], '2027-01-04')
        self.action('calendar.unlink', goal)
        self.assertEqual(self.item(goal)['calendar'], {})
        edit(None)
        self.deny(self.action, 'calendar.add', goal)

    def test_m06_board_acl_evidence_and_reveal(self):
        wish = self.change('create', kind='wish', title='Garden')
        media = self.query(f"""SELECT app_internal.register_media(repeat('a',64),'{key()}',
            'Tea set','image/png','media','{key()}',68,repeat('e',64))""")
        diary = self.query(f"""SELECT app_internal.create_diary_entry(repeat('a',64),'{key()}',
            '2026-09-12','Garden diary','Secret text')""")
        book = self.query(f"""SELECT app_internal.register_photobook(repeat('a',64),'{key()}',
            'Garden book',NULL,'portrait')""")
        def pins(who='a'):
            return self.item(wish, who)['pins']
        def pin(op, row, **fields):
            return self.action('pin.'+op, wish, pin=row['id'], revision=row['revision'], **fields)
        for kind, source in [('media',media),('diary',diary),('book',book)]:
            self.action('pin.add', wish, kind=kind, source=source)
        self.assertEqual([p['source'] for p in pins()], [media,diary,book])
        self.assertNotIn('Secret text', json.dumps(pins()))
        pin('cover', pins()[0])
        self.assertTrue(pins()[0]['cover'])
        self.share(wish)
        self.assertEqual(pins('b'), [])
        self.assertEqual(self.items('b',view='boardSources',kind='book'), [])
        self.assertEqual(self.items('b',view='boardSources',kind='diary'), [])
        self.assertEqual(self.items(view='boardSources',kind='book')[0]['source'], book)
        self.assertEqual(self.items(view='boardSources',kind='diary')[0]['source'], diary)
        self.assertIsNone(self.items('b',view='boardMedia',id=wish,pin=pins()[0]['id']))
        self.deny(self.action,'pin.add',wish,'b',kind='media',source=media)
        self.deny(self.action,'pin.add',wish,kind='url',url='javascript:alert(1)')
        self.action('pin.add',wish,kind='url',url='https://example.org/garden',description='Tư liệu')
        self.action('pin.add',wish,'b',kind='note',description='Ghi chú')
        url, note = pins('b')
        pin('move',note,other=url['id'],otherRevision=url['revision'])
        self.assertEqual([p['kind'] for p in pins('b')], ['note','url'])
        self.deny(pin,'edit',note,description='Stale edit')
        self.assertEqual(self.query(f"SELECT count(*) FROM media_library.media WHERE id='{media}'"), '1')
        self.query(f"UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id='{media}'")
        self.assertTrue(pins()[0]['unavailable'])
        self.assertNotIn(media, json.dumps(self.item(wish)))
        self.assertEqual(len(pins('b')),2)
        self.query(f"UPDATE account_platform.resources SET deleted_at=NULL WHERE id='{media}'")
        pin('remove', pins()[0])
        self.assertEqual(self.query(f"SELECT count(*) FROM media_library.media_usage_links WHERE media_id='{media}' AND revoked_at IS NULL"), '0')
        goal = self.change('goal.create', title='Photo',method='outcome',criteria='Done',activate=True)
        self.action('goal.progress',goal,met=True)
        self.action('goal.confirm',goal)
        self.action('achievement.create',goal,achievedOn='2026-10-11')
        achievement = self.item(goal)['achievements'][0]['id']
        self.deny(self.action,'pin.add',wish,evidence=achievement,kind='media',source=media)
        self.action('pin.add',goal,evidence=achievement,kind='media',source=media)
        self.assertEqual(self.item(goal)['pins'][0]['evidence'], achievement)
        surprise = key()
        self.query(f"""SELECT app_internal.register_secret_surprise(repeat('a',64),'{key()}','{surprise}',
            '{self.b}',NULL,'Secret tea','Sealed message',now()+interval '1 hour','UTC','secret',NULL)""")
        self.deny(self.action,'pin.add',goal,evidence=achievement,kind='surprise',source=surprise)
        self.assertEqual(self.items('b',view='boardSources',kind='surprise'), [])
        self.query(f"""UPDATE special_moments.secret_surprises SET reveal_at=now()-interval '1 second' WHERE id='{surprise}';
            SELECT app_internal.read_secret_surprise(repeat('b',64),'{surprise}')""")
        self.action('pin.add',goal,evidence=achievement,kind='surprise',source=surprise)
        self.share(goal)
        self.assertEqual(self.item(goal,'b')['pins'][0]['title'], 'Secret tea')
        self.query(f"UPDATE account_platform.resource_grants SET revoked_at=now() WHERE resource_id='{surprise}'")
        self.assertEqual(self.item(goal,'b')['pins'], [])
        capsule=self.query(f"""SELECT app_internal.register_time_capsule(repeat('a',64),'{key()}','{self.b}',
            NULL,'Letter','Sealed',clock_timestamp()+interval '3 seconds','UTC')""")
        self.deny(self.action,'pin.add',goal,'b',kind='capsule',source=capsule)
        self.query(f"""SELECT pg_sleep(3);
          SELECT app_internal.act_on_time_capsule(repeat('b',64),'{capsule}','open')""")
        self.action('pin.add',goal,'b',kind='capsule',source=capsule)
        self.assertEqual(self.item(goal,'b')['pins'][0]['source'],capsule)
        self.query(f"SELECT app_internal.act_on_time_capsule(repeat('a',64),'{capsule}','revoke')")
        self.assertNotIn(capsule,json.dumps(self.item(goal,'b')))
        self.action('achievement.delete',goal,achievement=achievement)
        self.assertEqual(self.query(f"SELECT count(*) FROM media_library.media_usage_links WHERE media_id='{media}' AND revoked_at IS NULL"), '0')
        self.assertEqual(self.query(f"SELECT count(*) FROM media_library.media WHERE id='{media}'"), '1')

    def test_m06_hide_keeps_history_and_denies_detail_and_restore(self):
        item = self.change('create', kind='wish', title='Hidden wish')
        self.action('trash', item)
        version = self.item(item)['version']
        self.deny(self.action, 'purge', item, confirmed=True)
        self.query(f"""UPDATE account_platform.trashed_items
            SET trashed_at=now()-interval '32 days', expires_at=now()-interval '2 days'
            WHERE source_id='{item}'""")
        self.deny(self.change, 'purge', 'b', id=item, version=version, confirmed=True)
        self.deny(self.action, 'purge', item, confirmed=False)
        command = key()
        for _ in range(2):
            self.change('purge', cmd=command, id=item, version=version, confirmed=True)
        self.assertEqual(self.query(f"""SELECT action FROM app_internal.audit_events
            WHERE module='M06' AND command_id='{command}'"""), 'trash.item.hide')
        self.deny(self.item, item)
        self.deny(self.change, 'restore', id=item, version=version)
        self.assertNotIn(item, [x['id'] for x in self.items()])
        self.assertEqual(self.query(f"""SELECT count(*) FROM bucket_list.items i
            JOIN account_platform.trashed_items t ON t.source_id=i.id
            WHERE i.id='{item}' AND t.state='trashed' AND t.hidden_at IS NOT NULL
                AND EXISTS (SELECT FROM bucket_list.history h WHERE h.item_id=i.id)"""), '1')

    def test_m06_recovery_search_insights_export_and_restore(self):
        import uuid
        from local_db import compose, sql

        place = self.place_write('place', name='Quán riêng', categories=['cafe'], tags=[], details={})
        trip = self.write('trip.create', title='Chuyến đi riêng', status='planning',
                          dateCertainty='confirmed', startDate='2027-05-01', endDate='2027-05-03')
        media = self.query(f"""SELECT app_internal.register_media(repeat('a',64),'{key()}',
            'Ảnh riêng','image/png','media','{key()}',68,repeat('f',64))""")
        wish = self.change('create', kind='wish', title='Mơ ước nguồn', category='Biển', tags=['he'])
        private_goal = self.change(
            'goal.create', title='Mục tiêu bí mật', category='Riêng tư', method='numeric',
            target=12, current=12, unit='lần', deadline='2026-01-10', activate=True, wish=wish,
            wishVersion=self.item(wish)['version'])
        self.action('milestone.create', private_goal, title='Mốc tìm kiếm', due='2028-02-01')
        self.action('task.create', private_goal, title='Việc tìm kiếm')
        self.action('goal.confirm', private_goal)
        self.action('achievement.create', private_goal, achievedOn='2026-03-01', title='Thành tựu tìm kiếm')

        shared_goal = self.change(
            'goal.create', title='Kế hoạch chung', category='Du lịch', method='linked',
            metric='trip', sourceId=trip, deadline='2027-06-01', activate=True)
        self.action('milestone.create', shared_goal, title='Mốc sắp tới', due='2027-05-15')
        self.action('calendar.add', shared_goal)
        event = self.item(shared_goal)['calendar'][shared_goal]['id']
        self.action('pin.add', shared_goal, kind='media', source=media, description='Ảnh bìa')
        self.action('pin.add', shared_goal, kind='place', source=place, description='Địa điểm')
        self.share(shared_goal, 'viewer')

        self.change(
            'goal.create', title='Mục tiêu trễ', method='checklist', criteria='Xong',
            deadline='2025-12-01', activate=True)

        search_a = self.items('a', view='search', query='tìm kiếm', today='2026-12-26')
        self.assertEqual(search_a['count'], 1)
        self.assertEqual(search_a['items'][0]['id'], private_goal)
        search_b = self.items('b', view='search', query='tìm kiếm', today='2026-12-26')
        self.assertEqual(search_b['count'], 0)
        self.assertNotIn('Riêng tư', search_b['categories'])
        self.assertNotIn('Biển', search_b['categories'])
        self.assertEqual(self.items('b', view='search', linkedModule='M02', today='2026-12-26')['count'], 0)
        self.assertEqual(self.items('a', view='search', linkedModule='M05', today='2026-12-26')['count'], 1)
        self.assertEqual(self.items('a', view='search', state='overdue', today='2026-12-26')['count'], 1)
        self.assertEqual(self.items('b', view='search', state='overdue', today='2026-12-26')['count'], 0)

        ins_a = self.items('a', view='insights', scope='all', today='2026-12-26')
        ins_b = self.items('b', view='insights', scope='all', today='2026-12-26')
        self.assertEqual(ins_a['goalsCompleted'], 1)
        self.assertEqual(ins_a['goalsOverdue'], 1)
        self.assertEqual(ins_a['missingMetricGoals'], 1)
        self.assertEqual(ins_a['achievementsTotal'], 1)
        self.assertEqual(ins_b['goalsCompleted'], 0)
        self.assertEqual(ins_b['goalsOverdue'], 0)
        self.assertEqual(ins_b['wishesTotal'], 0)

        cmd_exp = key()
        job_a = self.change('export.create', cmd=cmd_exp, scope='all', confirmed=True)
        self.assertEqual(job_a, self.change('export.create', cmd=cmd_exp, scope='all', confirmed=True))
        job_b = self.change('export.create', 'b', scope='shared', confirmed=True)
        self.deny(self.items, 'b', view='export_read', job=job_a)
        self.deny(self.items, 'a', view='export_read', job=job_b)
        exp_a = self.items('a', view='export_read', job=job_a)
        exp_b = self.items('b', view='export_read', job=job_b)
        self.assertIn(private_goal, json.dumps(exp_a))
        self.assertIn(shared_goal, json.dumps(exp_b))
        for hidden in (private_goal, 'Mục tiêu bí mật', media, place, trip, event):
            self.assertNotIn(hidden, json.dumps(exp_b))

        restored = 'ourspace_test_' + uuid.uuid4().hex
        archive = compose('exec', '-T', 'db', 'pg_dump', '-U', 'ourspace_owner', '-Fc', self.db, capture_output=True)
        sql('CREATE DATABASE ' + restored)
        self.addCleanup(lambda: sql('DROP DATABASE ' + restored))
        compose('exec', '-T', 'db', 'pg_restore', '-U', 'ourspace_owner', '--exit-on-error',
                '-d', restored, input=archive.stdout)
        original_db = self.db
        def strip_checked(items):
            cleaned = json.loads(json.dumps(items))
            for entry in cleaned:
                if entry.get('goal') and isinstance(entry['goal'].get('linked'), dict):
                    entry['goal']['linked'].pop('checked', None)
            return cleaned
        try:
            self.db = restored
            self.assertEqual(strip_checked(self.items('a', view='export_read', job=job_a)['items']),
                             strip_checked(exp_a['items']))
            self.assertEqual(strip_checked(self.items('b', view='export_read', job=job_b)['items']),
                             strip_checked(exp_b['items']))
            self.place_write('place.trash', id=place, version=1, confirmed=True)
            restored_shared = self.item(shared_goal)
            self.assertTrue(any(p.get('unavailable') for p in restored_shared['pins']))
            self.assertNotIn(place, json.dumps(restored_shared))
        finally:
            self.db = original_db

        self.deny(self.action, 'trash', shared_goal, 'b')
        self.action('trash', shared_goal)
        self.assertEqual(self.query(f"""SELECT expires_at-trashed_at=interval '30 days'
            FROM account_platform.trashed_items WHERE source_id='{shared_goal}' AND source_module='M06'"""), 't')
        trash_id = self.item(shared_goal)['trashId']
        self.assertFalse(self.item(shared_goal)['canPurge'])
        self.deny(self.action, 'purge', shared_goal, confirmed=True)
        self.deny(self.query, f"SELECT app_internal.purge_trashed_item(repeat('a',64),'{key()}','{trash_id}')")
        self.assertEqual(self.item(shared_goal)['trashId'], trash_id)
        self.deny(self.item, shared_goal, 'b')
        self.assertEqual(self.items('b', view='export_read', job=job_b)['items'], [])
        for tbl, ref in [('food_places.places', place), ('travel_planner.trips', trip),
                         ('media_library.media', media), ('couple_calendar.events', event)]:
            self.assertEqual(self.query(f"SELECT count(*) FROM {tbl} WHERE id='{ref}'"), '1')

        import subprocess
        with self.assertRaises(subprocess.CalledProcessError):
            self.query(f"SELECT app_internal.restore_trashed_item(repeat('b',64),'{key()}','{trash_id}')")
        self.query(f"SELECT app_internal.restore_trashed_item(repeat('a',64),'{key()}','{trash_id}')")
        after_restore = self.item(shared_goal)
        self.assertFalse(after_restore['isShared'])
        self.assertFalse(after_restore['missingAfterRestore'])
        self.deny(self.item, shared_goal, 'b')
        self.assertEqual(after_restore['calendar'][shared_goal]['id'], event)

        self.action('trash', shared_goal)
        self.place_write('place.trash', id=place, version=1, confirmed=True)
        self.action('restore', shared_goal)
        after_loss = self.item(shared_goal)
        self.assertTrue(after_loss['missingAfterRestore'])
        self.assertTrue(any(p.get('unavailable') for p in after_loss['pins']))
        self.assertEqual(self.query(f"SELECT deleted_at IS NOT NULL FROM account_platform.resources WHERE id='{place}'"), 't')

        self.action('trash', shared_goal)
        self.query(f"""UPDATE account_platform.trashed_items
            SET expires_at=now()-interval '1 day', trashed_at=now()-interval '31 days'
            WHERE source_id='{shared_goal}' AND source_module='M06'""")
        self.assertTrue(self.item(shared_goal)['canPurge'])
        self.deny(self.query, f"SELECT app_internal.purge_trashed_item(repeat('a',64),'{key()}','{trash_id}')")
        self.assertEqual(self.query("SELECT app_internal.purge_expired_trashed_items(repeat('a',64))"), '1')
        self.assertEqual(self.query(f"SELECT count(*) FROM bucket_list.items WHERE id='{shared_goal}'"), '0')
        self.assertEqual(self.query(f"SELECT count(*) FROM media_library.media_usage_links WHERE consumer_resource_id='{shared_goal}' AND revoked_at IS NULL"), '0')
        for tbl, ref in [('food_places.places', place), ('travel_planner.trips', trip),
                         ('media_library.media', media), ('couple_calendar.events', event),
                         ('bucket_list.items', wish)]:
            self.assertEqual(self.query(f"SELECT count(*) FROM {tbl} WHERE id='{ref}'"), '1')

        # REV-0075 (H1): trashing an unfinished Goal with active confirmation bumps definition.
        both = self.change('goal.create', title='Hai người', method='outcome', criteria='Xong',
                           confirmationMode='both', activate=True)
        self.share(both, 'editor')
        self.action('goal.progress', both, met=True)
        self.action('goal.confirm', both, 'b')
        self.assertEqual(self.item(both)['goal']['definition'], 1)
        self.action('trash', both)
        self.action('restore', both)
        self.assertEqual(self.item(both)['goal']['definition'], 2)
        self.share(both, 'editor')
        self.action('goal.confirm', both)
        self.assertEqual(self.item(both)['goal']['state'], 'active')
        self.assertEqual(len(self.item(both)['goal']['confirmations']), 1)

        # REV-0076 (M1): direct export sanitizes internal fields, excludes trashed items, marks references.
        self.action('trash', both)
        direct = self.items('a', view='export_direct')
        self.assertIn('notice', direct)
        self.assertNotIn(both, json.dumps(direct))
        for field in ('ownerId', 'actorId', 'partner', 'grant', 'history'):
            for row in direct['items']:
                self.assertNotIn(field, row)
        self.deny(self.items, 'b', view='export_direct', id=private_goal)
