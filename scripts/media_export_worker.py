"""Poll the authenticated in-app M02 media export worker endpoint."""
import json
import os
import signal
import time
from urllib.error import HTTPError, URLError
from urllib.parse import urlsplit
from urllib.request import Request, urlopen


def run(max_polls=None, opener=urlopen, sleeper=time.sleep):
    origin = os.environ.get('APP_ORIGIN', '').rstrip('/')
    token = os.environ.get('MEDIA_EXPORT_WORKER_TOKEN', '')
    parsed = urlsplit(origin)
    local_http_hosts = {'localhost', '127.0.0.1', '::1', 'host.docker.internal'}
    if (parsed.scheme not in {'http', 'https'} or not parsed.hostname
            or parsed.username or parsed.password or parsed.path or parsed.query or parsed.fragment
            or (parsed.scheme == 'http' and parsed.hostname not in local_http_hosts)):
        raise ValueError('APP_ORIGIN must use HTTPS or an approved local HTTP host')
    if len(token) < 43 or any(char not in 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-' for char in token):
        raise ValueError('MEDIA_EXPORT_WORKER_TOKEN is not configured safely')
    if max_polls is not None and (not isinstance(max_polls, int) or max_polls < 1):
        raise ValueError('max_polls must be a positive integer')
    interval = max(1, min(60, int(os.environ.get('MEDIA_EXPORT_POLL_SECONDS', '5'))))
    stopping = False

    def stop(_signum, _frame):
        nonlocal stopping
        stopping = True

    signal.signal(signal.SIGINT, stop)
    signal.signal(signal.SIGTERM, stop)
    endpoint = origin + '/api/internal/media-export/worker'
    polls = 0
    while not stopping:
        request = Request(endpoint, headers={'Authorization': 'Bearer ' + token}, method='POST')
        try:
            with opener(request, timeout=150) as response:
                result = response.read(4096).decode('utf-8', errors='replace')
            outcome = json.loads(result).get('result')
            if outcome == 'completed':
                print('Media export worker completed a job.')
            elif outcome != 'idle':
                print('Media export worker job failed or outcome unknown.')
        except (HTTPError, URLError, TimeoutError, ValueError, AttributeError):
            print('Media export worker endpoint unavailable; retrying.')
        polls += 1
        if max_polls is not None and polls >= max_polls:
            break
        if not stopping:
            sleeper(interval)


if __name__ == '__main__':
    run()
