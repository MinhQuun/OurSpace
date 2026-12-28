"""Local-only M08 outbox consumer. No email, push, or application sessions."""
import argparse
import re
import subprocess
import time

from local_db import sql


def tick(database):
    if not re.fullmatch(r"ourspace(?:_[a-z0-9]+)*", database):
        raise ValueError("Invalid local database")
    # Commit delivery before attempting any notification. Only emit counts.
    return (
        int(sql("SELECT (app_internal.m08_run_letters()->>'delivered_count')::int + app_internal.m08_run_surprises();", database)),
        int(sql("SELECT app_internal.m08_letter_notices() + app_internal.m08_surprise_notices() + app_internal.m08_capsule_notices();", database)),
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--once", action="store_true")
    parser.add_argument("--database", default="ourspace")
    options = parser.parse_args()
    while True:
        try:
            delivered, notified = tick(options.database)
            if delivered or notified or options.once:
                print(f"Delivered {delivered}, notified {notified}", flush=True)
        except subprocess.CalledProcessError:
            if options.once:
                raise SystemExit("M08 worker unavailable") from None
            print("M08 worker unavailable. Retrying.", flush=True)
        if options.once:
            break
        time.sleep(5)
