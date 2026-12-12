"""Tracing contract checks with synthetic request content."""
import contextlib
import importlib.util
import io
import json
from pathlib import Path
from types import SimpleNamespace
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("api_telemetry_fixture", Path(__file__).parents[1] / "guest-identity/telemetry.py")
telemetry = importlib.util.module_from_spec(spec)
spec.loader.exec_module(telemetry)


class TracingTests(unittest.TestCase):
    def test_sampling_and_trace_validation(self):
        trace = "Root=1-12345678-123456789012345678901234;Parent=0123456789abcdef;Sampled=0"
        self.assertFalse(telemetry.trace_header(trace)["sampled"])
        self.assertIsNone(telemetry.trace_header("malformed"))

    def test_correlates_without_capturing_content_and_resets_context(self):
        @telemetry.request("fixture")
        def handler(event, context):
            with telemetry.Span("dynamodb.GetItem"):
                return {"statusCode": 200, "body": "secret-output"}
        output = io.StringIO()
        event = {"body": "secret-input", "headers": {"authorization": "secret-token"}, "requestContext": {"requestId": "gateway-fixture"}}
        with patch.dict("os.environ", {"_X_AMZN_TRACE_ID": ""}), contextlib.redirect_stdout(output):
            response = handler(event, SimpleNamespace(aws_request_id="lambda-fixture"))
        events = [json.loads(line) for line in output.getvalue().splitlines()]
        self.assertEqual(response["headers"]["x-agentbaby-request-id"], "lambda-fixture")
        self.assertEqual({e["request_id"] for e in events}, {"lambda-fixture"})
        self.assertEqual(events[0]["gateway_request_id"], "gateway-fixture")
        self.assertNotIn("secret-", output.getvalue())
        self.assertIsNone(telemetry._CONTEXT.get())

    def test_failed_operations_export_fault_flag_without_exception_text(self):
        output = io.StringIO()
        c = {"request_id": "fixture", "gateway_id": None, "trace": None, "start": telemetry.time.perf_counter()}
        token = telemetry._CONTEXT.set(c)
        try:
            with contextlib.redirect_stdout(output), self.assertRaises(ValueError):
                with telemetry.Span("fixture.operation"):
                    raise ValueError("private-error-details")
        finally:
            telemetry._CONTEXT.reset(token)
        record = json.loads(output.getvalue())
        self.assertTrue(record["failed"])
        self.assertNotIn("private-error-details", output.getvalue())


if __name__ == "__main__":
    unittest.main()
