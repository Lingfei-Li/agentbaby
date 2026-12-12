"""Fixed operation timings and X-Ray subsegments. Request content is never recorded."""

import contextvars
import functools
import json
import os
import secrets
import socket
import time

_CONTEXT = contextvars.ContextVar("api_telemetry", default=None)
_COLD = True


def trace_header(value):
    parts = dict(part.split("=", 1) for part in value.split(";") if "=" in part)
    root, parent = parts.get("Root", ""), parts.get("Parent", "")
    try:
        if len(root) != 35 or root[:2] != "1-" or root[10] != "-" or len(parent) != 16:
            return None
        int(root[2:10] + root[11:] + parent, 16)
    except ValueError:
        return None
    return {"root": root, "parent": parent, "sampled": parts.get("Sampled") == "1"}


class Span:
    def __init__(self, name):
        self.name = name
        self.context = _CONTEXT.get()
        self.start = time.perf_counter()
        self.wall = time.time()
        self.id = secrets.token_hex(8)

    def __enter__(self):
        return self

    def __exit__(self, exception_type, exception, traceback):
        self.finish(exception_type is not None)

    def finish(self, failed=False):
        if self.context is None:
            return
        elapsed = time.perf_counter() - self.start
        trace = self.context["trace"]
        print(json.dumps({
            "event": "api_span", "request_id": self.context["request_id"],
            "gateway_request_id": self.context["gateway_id"],
            "trace_id": trace["root"] if trace else None,
            "span_id": self.id, "parent_id": trace["parent"] if trace else None,
            "stage": self.name, "start_ms": (self.start - self.context["start"]) * 1000,
            "duration_ms": elapsed * 1000, "completion": "returned", "failed": failed,
        }))
        if trace and trace["sampled"] and os.environ.get("AWS_XRAY_DAEMON_ADDRESS"):
            document = {
                "name": self.name, "id": self.id, "trace_id": trace["root"],
                "parent_id": trace["parent"], "type": "subsegment",
                "start_time": self.wall, "end_time": self.wall + elapsed, "fault": failed,
            }
            try:
                host, port = os.environ["AWS_XRAY_DAEMON_ADDRESS"].rsplit(":", 1)
                with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as client:
                    client.setblocking(False)
                    client.sendto(b'{"format":"json","version":1}\n' + json.dumps(document).encode(), (host, int(port)))
            except (OSError, ValueError):
                pass


def stage(name):
    def decorate(function):
        @functools.wraps(function)
        def call(*args, **kwargs):
            span = Span(name)
            failed = True
            try:
                result = function(*args, **kwargs)
                failed = False
                return result
            finally:
                span.finish(failed)
        return call
    return decorate


def request(name):
    def decorate(function):
        @functools.wraps(function)
        def call(event, context):
            global _COLD
            cold, _COLD = _COLD, False
            current = {
                "request_id": getattr(context, "aws_request_id", "local"), "start": time.perf_counter(),
                "gateway_id": event.get("requestContext", {}).get("requestId"),
                "trace": trace_header(os.environ.get("_X_AMZN_TRACE_ID", "")),
            }
            token = _CONTEXT.set(current)
            result = None
            failed = True
            try:
                result = stage(name)(function)(event, context)
                failed = False
                if isinstance(result, dict) and "statusCode" in result:
                    result.setdefault("headers", {})["x-agentbaby-request-id"] = current["request_id"]
                return result
            finally:
                print(json.dumps({
                    "event": "api_request", "service": name, "request_id": current["request_id"],
                    "trace_id": current["trace"]["root"] if current["trace"] else None,
                    "cold_start": cold, "runtime_error": failed,
                    "status": result.get("statusCode") if isinstance(result, dict) else None,
                    "duration_ms": (time.perf_counter() - current["start"]) * 1000,
                }))
                _CONTEXT.reset(token)
        return call
    return decorate


def instrument(client):
    def begin(model, context, **kwargs):
        context["agentbaby_span"] = Span("dynamodb." + model.name)

    def finish(context, http_response=None, **kwargs):
        span = context.pop("agentbaby_span", None)
        if span:
            span.finish(http_response is None or http_response.status_code >= 400)

    client.meta.events.register("before-call.dynamodb", begin)
    client.meta.events.register("after-call.dynamodb", finish)
    client.meta.events.register("after-call-error.dynamodb", finish)
