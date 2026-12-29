"""Run one disjoint part of the complete Quality PostgreSQL suite."""
import argparse
import unittest
from collections import Counter

import integration_db
import m08_reveal_integration
import m08_workspace_integration
import m09_interaction_integration


# Route inherited MigrationIntegrationTests by the method's defining module.
# Keep class fixtures (notably M08/M09) together on the same runner.
SHARDS = {
    1: ('photobooks_', 'media_'),
    2: ('places_', 'travel_planner_', 'calendar_'),
    3: ('bucket_list', 'budget_savings', 'account_platform'),
    4: ('platform', 'm08_', 'm09_', 'm10_'),
}


def discover():
    for module in (integration_db, m08_reveal_integration,
                   m08_workspace_integration, m09_interaction_integration):
        for suite in unittest.defaultTestLoader.loadTestsFromModule(module):
            yield from suite


def partition(tests):
    groups = {key: [] for key in SHARDS}
    seen = Counter()
    for test in tests:
        module = getattr(test, test._testMethodName).__module__.split('.')[-1]
        owners = [key for key, prefixes in SHARDS.items() if module.startswith(prefixes)]
        seen[test.id()] += 1
        if len(owners) != 1 or seen[test.id()] != 1:
            raise ValueError(f'Invalid Quality assignment for {test.id()} ({module}): {owners}')
        groups[owners[0]].append(test)
    if not all(groups.values()):
        raise ValueError('Empty PostgreSQL shard')
    return groups


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('shard', type=int, choices=SHARDS)
    args = parser.parse_args()
    groups = partition(discover())
    selected = groups[args.shard]
    print(f'PostgreSQL {args.shard}: {len(selected)} of {sum(map(len, groups.values()))}', flush=True)
    result = unittest.TextTestRunner(verbosity=2).run(unittest.TestSuite(selected))
    return not result.wasSuccessful() or result.testsRun != len(selected) or bool(result.skipped)


if __name__ == '__main__':
    raise SystemExit(main())
