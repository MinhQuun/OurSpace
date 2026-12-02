import io
import os
import sys
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch
from urllib.error import HTTPError

sys.path.insert(0, str(Path(__file__).resolve().parent))
from media_export_worker import run


class MediaExportWorkerRunnerTests(unittest.TestCase):
    def test_worker_retries_after_temporary_http_failure(self):
        requests = []

        def open_endpoint(request, timeout):
            requests.append((request, timeout))
            if len(requests) == 1:
                raise HTTPError(request.full_url, 503, "temporarily unavailable", {}, io.BytesIO())
            return io.BytesIO(b'{"result":"idle"}')

        environment = {
            "APP_ORIGIN": "http://host.docker.internal:3100",
            "MEDIA_EXPORT_WORKER_TOKEN": "a" * 43,
            "MEDIA_EXPORT_POLL_SECONDS": "3",
        }
        output = io.StringIO()
        with patch.dict(os.environ, environment, clear=True), \
                patch("media_export_worker.signal.signal"), \
                patch("media_export_worker.time.sleep") as sleep, \
                redirect_stdout(output):
            run(max_polls=2, opener=open_endpoint, sleeper=sleep)

        self.assertEqual(len(requests), 2)
        self.assertEqual(requests[0][1], 150)
        self.assertEqual(requests[0][0].get_method(), "POST")
        self.assertEqual(requests[0][0].get_header("Authorization"), "Bearer " + "a" * 43)
        sleep.assert_called_once_with(3)
        self.assertIn("endpoint unavailable; retrying", output.getvalue())
        self.assertNotIn("a" * 43, output.getvalue())

    def test_worker_rejects_non_loopback_http_origin(self):
        environment = {
            "APP_ORIGIN": "http://example.com:3100",
            "MEDIA_EXPORT_WORKER_TOKEN": "a" * 43,
        }
        with patch.dict(os.environ, environment, clear=True), \
                patch("media_export_worker.signal.signal"):
            with self.assertRaisesRegex(ValueError, "HTTPS or an approved local HTTP host"):
                run(max_polls=1, opener=lambda *_args, **_kwargs: self.fail("poll must not start"))


if __name__ == "__main__":
    unittest.main()
