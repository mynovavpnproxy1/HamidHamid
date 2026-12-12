"""Unit tests for the in-process sliding window rate limiter.

`rate_limit.SlidingWindowLimiter` is a standalone helper (not yet wired into the
API routes), so it is exercised directly together with `client_key`.
"""

from __future__ import annotations

from types import SimpleNamespace

import pytest
from fastapi import HTTPException

from app import rate_limit


def test_allows_requests_below_the_limit():
    limiter = rate_limit.SlidingWindowLimiter(limit=3, window_seconds=60)
    limiter.check("user-a")
    limiter.check("user-a")
    limiter.check("user-a")


def test_blocks_the_request_that_exceeds_the_limit():
    limiter = rate_limit.SlidingWindowLimiter(limit=2, window_seconds=60)
    limiter.check("user-a")
    limiter.check("user-a")
    with pytest.raises(HTTPException) as exc_info:
        limiter.check("user-a")
    assert exc_info.value.status_code == 429
    assert exc_info.value.detail == "Too many requests"


def test_events_expire_when_they_leave_the_window(monkeypatch):
    ticks = iter([0.0, 1.0, 2.0, 100.0])
    monkeypatch.setattr(rate_limit.time, "monotonic", lambda: next(ticks))

    limiter = rate_limit.SlidingWindowLimiter(limit=3, window_seconds=30)
    limiter.check("key")   # 0.0
    limiter.check("key")   # 1.0
    limiter.check("key")   # 2.0
    # At 100.0 the earlier events are outside the 30s window, so the window
    # is empty again and a fourth request is allowed despite the limit.
    limiter.check("key")   # 100.0


def test_boundary_event_at_exact_cutoff_is_expired(monkeypatch):
    ticks = iter([10.0, 39.9, 40.0])
    monkeypatch.setattr(rate_limit.time, "monotonic", lambda: next(ticks))

    limiter = rate_limit.SlidingWindowLimiter(limit=1, window_seconds=30)
    limiter.check("key")                   # 10.0
    with pytest.raises(HTTPException):    # 39.9 -> still inside (cutoff 9.9)
        limiter.check("key")
    limiter.check("key")                   # 40.0 -> cutoff 10.0 expires event at <=10.0


def test_limit_is_enforced_per_key():
    limiter = rate_limit.SlidingWindowLimiter(limit=1, window_seconds=60)
    limiter.check("user-a")
    limiter.check("user-b")
    limiter.check("user-c")
    with pytest.raises(HTTPException):
        limiter.check("user-a")


def test_client_key_prefers_x_forwarded_for_first_value():
    request = SimpleNamespace(
        headers={"X-Forwarded-For": "203.0.113.9, 198.51.100.7"},
        client=SimpleNamespace(host="10.0.0.1"),
    )
    assert rate_limit.client_key(request) == "203.0.113.9"


def test_client_key_falls_back_to_direct_client_host():
    request = SimpleNamespace(
        headers={},
        client=SimpleNamespace(host="192.0.2.10"),
    )
    assert rate_limit.client_key(request) == "192.0.2.10"


def test_client_key_returns_unknown_without_client_information():
    request = SimpleNamespace(headers={}, client=None)
    assert rate_limit.client_key(request) == "unknown"