from __future__ import annotations

from agentguard.proxy.guard import duration


def test_duration_says_seconds_under_a_minute() -> None:
    assert duration(0.2) == "1 s"
    assert duration(45) == "45 s"
    assert duration(60) == "1 min"
    assert duration(300) == "5 min"
