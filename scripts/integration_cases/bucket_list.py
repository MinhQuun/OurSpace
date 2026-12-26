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
