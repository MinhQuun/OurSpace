"""Poll the authenticated in-app M02 media export worker endpoint."""
import os
import signal
import time
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen


def run():
    origin = os.environ.get('APP_ORIGIN', '').rstrip('/')
    token = os.environ.get('MEDIA_EXPORT_WORKER_TOKEN', '')
    if not origin.startswith(('https://', 'http://localhost:', 'http://127.0.0.1:')):
        raise ValueError('APP_ORIGIN must use HTTPS or loopback HTTP')
    if len(token) < 43 or any(char not in 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-' for char in token):
        raise ValueError('MEDIA_EXPORT_WORKER_TOKEN is not configured safely')
    interval = max(1, min(60, int(os.environ.get('MEDIA_EXPORT_POLL_SECONDS', '5'))))
    stopping = False

    def stop(_signum, _frame):
        nonlocal stopping
        stopping = True

    signal.signal(signal.SIGINT, stop)
    signal.signal(signal.SIGTERM, stop)
    endpoint = origin + '/api/internal/media-export/worker'
    while not stopping:
        request = Request(endpoint, headers={'Authorization': 'Bearer ' + token}, method='POST')
        try:
            with urlopen(request, timeout=150) as response:
                result = response.read(4096).decode('utf-8', errors='replace')
            if '"result":"idle"' not in result:
                print('Media export worker processed a job.')
        except (HTTPError, URLError, TimeoutError):
            print('Media export worker endpoint unavailable; retrying.')
        if not stopping:
            time.sleep(interval)


if __name__ == '__main__':
    run()
