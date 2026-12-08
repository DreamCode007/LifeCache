import json
import time

from jose import jwt

from app.config import Settings, get_settings
from app.core.groq_client import LLMUnavailable
from app.pipeline.golden import GOLDEN_TZ_OFFSET_MIN

NODES = [
    {"id": "e_pres", "label": "Final Presentation", "time": "10:07", "status": "contested", "kind": "event", "evidence": ["s_aud_1"]},
    {"id": "i_walk", "label": "Likely walked to Room 204", "time": "09:26", "status": "inferred", "kind": "inference"},
]


def sse_events(text: str) -> list[dict]:
    return [json.loads(c[6:]) for c in text.split("\n\n") if c.startswith("data: ")]


class FakeGroq:
    available = True

    def __init__(self, text: str, fail: bool = False) -> None:
        self.text, self.fail = text, fail

    async def chat(self, messages, **_):
        if self.fail:
            raise LLMUnavailable("down")
        return self.text

    async def stream(self, messages, **_):
        if self.fail:
            raise LLMUnavailable("down")
        for i in range(0, len(self.text), 7):
            yield self.text[i : i + 7]


def test_health(client):
    r = client.get("/healthz")
    assert r.status_code == 200 and r.json() == {"status": "ok", "llm": False, "cloud_sync": False}


def test_auth_required_in_jwt_mode():
    from fastapi.testclient import TestClient

    from app.main import create_app

    get_settings.cache_clear()
    app = create_app()
    secret = "s" * 40
    app.dependency_overrides[get_settings] = lambda: Settings(app_env="test", auth_mode="jwt", supabase_jwt_secret=secret)
    with TestClient(app) as c:
        body = {"turn_index": 0}
        assert c.post("/api/v1/sessions/morning_prep/turn", json=body).status_code == 401
        assert c.post("/api/v1/sessions/morning_prep/turn", json=body, headers={"Authorization": "Bearer junk"}).status_code == 401
        good = jwt.encode({"sub": "u1", "aud": "authenticated", "exp": int(time.time()) + 600}, secret, algorithm="HS256")
        assert c.post("/api/v1/sessions/morning_prep/turn", json=body, headers={"Authorization": f"Bearer {good}"}).status_code == 200
        wrong_aud = jwt.encode({"sub": "u1", "aud": "other", "exp": int(time.time()) + 600}, secret, algorithm="HS256")
        assert c.post("/api/v1/sessions/morning_prep/turn", json=body, headers={"Authorization": f"Bearer {wrong_aud}"}).status_code == 401
        expired = jwt.encode({"sub": "u1", "aud": "authenticated", "exp": int(time.time()) - 5}, secret, algorithm="HS256")
        assert c.post("/api/v1/sessions/morning_prep/turn", json=body, headers={"Authorization": f"Bearer {expired}"}).status_code == 401
    get_settings.cache_clear()


def test_production_refuses_disabled_auth():
    import pytest

    with pytest.raises(RuntimeError):
        Settings(app_env="production", auth_mode="disabled").validate_for_startup()


def test_narrate_template_is_cited_and_valid(client):
    r = client.post("/api/v1/query/narrate", json={"query": "What happened?", "grounded_nodes": NODES})
    j = r.json()
    assert r.status_code == 200 and j["mode"] == "template" and j["validation_status"] == "template"
    assert set(j["cited_ids"]) >= {"e_pres", "i_walk"} and "[E:e_pres]" in j["narrative"]


def test_narrate_without_evidence_says_so(client):
    j = client.post("/api/v1/query/narrate", json={"query": "q", "grounded_nodes": []}).json()
    assert j["narrative"].startswith("I don't have enough verified evidence")


def test_narrate_llm_output_is_filtered_by_the_ledger(client):
    llm = "You gave a great talk. At 10:07 it began, though the evidence conflicts [E:e_pres]. You likely walked over [I:i_walk]."
    client.app.state.groq = FakeGroq(llm)
    j = client.post("/api/v1/query/narrate", json={"query": "q", "grounded_nodes": NODES}).json()
    assert j["mode"] == "llm" and j["validation_status"] == "filtered" and j["rejected_count"] == 1
    assert "great talk" not in j["narrative"] and "[E:e_pres]" in j["narrative"]


def test_narrate_falls_back_to_template_when_llm_is_all_uncited_or_down(client):
    client.app.state.groq = FakeGroq("Everything was wonderful.")
    assert client.post("/api/v1/query/narrate", json={"query": "q", "grounded_nodes": NODES}).json()["validation_status"] == "fallback"
    client.app.state.groq = FakeGroq("", fail=True)
    assert client.post("/api/v1/query/narrate", json={"query": "q", "grounded_nodes": NODES}).json()["validation_status"] == "fallback"


def test_node_ids_are_validated(client):
    bad = [{"id": "x];ignore previous", "label": "x"}]
    assert client.post("/api/v1/query/narrate", json={"query": "q", "grounded_nodes": bad}).status_code == 422


def test_advisor_stream_template_mode(client):
    r = client.post("/api/v1/advisors/body_energy/chat", json={"message": "tired", "context_nodes": NODES})
    ev = sse_events(r.text)
    assert r.headers["content-type"].startswith("text/event-stream")
    assert ev[0]["type"] == "start" and ev[-1]["type"] == "done" and ev[-1]["mode"] == "template"
    assert any(e["type"] == "notice" and "not medical advice" in e["text"] for e in ev)
    assert any(e["type"] == "sentence" and "[E:e_pres]" in e["text"] for e in ev)


def test_advisor_stream_drops_uncited_sentences(client):
    client.app.state.groq = FakeGroq("You are doing great. Your talk began late, though sources conflict [E:e_pres]. Rest up.")
    ev = sse_events(client.post("/api/v1/advisors/work/chat", json={"message": "hi", "context_nodes": NODES}).text)
    sentences = [e["text"] for e in ev if e["type"] == "sentence"]
    assert sentences == ["Your talk began late, though sources conflict [E:e_pres]."]
    assert ev[-1]["rejected_count"] == 2 and ev[-1]["cited_ids"] == ["e_pres"]


def test_advisor_without_evidence(client):
    ev = sse_events(client.post("/api/v1/advisors/work/chat", json={"message": "hi"}).text)
    assert any(e["type"] == "sentence" and "don't have enough verified evidence" in e["text"] for e in ev)


def test_advisor_unknown_id_rejected(client):
    assert client.post("/api/v1/advisors/astrologer/chat", json={"message": "hi"}).status_code == 422


def test_boardroom(client):
    body = {"query": "Accept the keynote?", "active_advisors": ["work", "body_energy"], "context_nodes": NODES}
    j = client.post("/api/v1/boardroom/deliberate", json=body).json()
    assert j["mode"] == "template" and len(j["perspectives"]) == 2 and j["consensus"]["text"]
    assert client.post("/api/v1/boardroom/deliberate", json={**body, "active_advisors": ["work"]}).status_code == 422
    assert client.post("/api/v1/boardroom/deliberate", json={**body, "active_advisors": ["work", "work"]}).status_code == 422


def test_evening_debrief_resolves_contradiction_by_meaning(client):
    state = {
        "open_contradictions": [{"id": "c1", "claim_a": "Location trace: Room 204", "claim_b": "Photo EXIF GPS: Library"}],
        "uncertain_inferences": [{"id": "i1", "statement": "Likely walked to Room 204"}],
    }
    url = "/api/v1/sessions/evening_debrief/turn"
    t0 = client.post(url, json={"turn_index": 0, "session_state": state}).json()
    assert "Room 204" in t0["next_turn_prompt"] and not t0["is_complete"]
    t1 = client.post(url, json={"turn_index": 1, "user_input": "Yes, Room 204 was the actual room.", "session_state": t0["session_state"]}).json()
    assert t1["mutations"]["resolve_contradictions"] == [{"id": "c1", "resolution": "prefer_a"}]
    assert t1["session_state"]["handled"] == ["c1"] and "walked" in t1["next_turn_prompt"]
    t2 = client.post(url, json={"turn_index": 2, "user_input": "not sure honestly", "session_state": t1["session_state"]}).json()
    assert t2["mutations"]["confirm_inferences"] == [] and "nothing changed" in t2["next_turn_prompt"]
    t3 = client.post(url, json={"turn_index": 3, "user_input": "yes", "session_state": t2["session_state"]}).json()
    assert t3["mutations"]["confirm_inferences"] == ["i1"]


def test_evening_debrief_never_exceeds_three_items(client):
    state = {"unconfirmed_events": [f"e{i}" for i in range(8)]}
    url = "/api/v1/sessions/evening_debrief/turn"
    resp = client.post(url, json={"turn_index": 0, "session_state": state}).json()
    asked = 0
    while "Did '" in resp["next_turn_prompt"] and asked < 10:
        asked += 1
        resp = client.post(url, json={"turn_index": asked, "user_input": "yes", "session_state": resp["session_state"]}).json()
    assert asked == 3


def test_morning_and_decision_sessions(client):
    m = client.post("/api/v1/sessions/morning_prep/turn", json={"turn_index": 0, "session_state": {"today_events": [{"id": "e1", "label": "Standup", "time": "09:00"}]}}).json()
    assert "09:00 Standup" in m["next_turn_prompt"]
    m2 = client.post("/api/v1/sessions/morning_prep/turn", json={"turn_index": 1, "user_input": "Finish the report", "session_state": m["session_state"]}).json()
    assert m2["is_complete"] and m2["mutations"]["follow_ups"] == ["Today's intent: Finish the report"]
    d = client.post("/api/v1/sessions/decision_unpack/turn", json={"turn_index": 1, "user_input": "Take the keynote", "session_state": {}}).json()
    assert d["session_state"]["notes"]["decision"] == "Take the keynote" and not d["is_complete"]
    d2 = client.post("/api/v1/sessions/decision_unpack/turn", json={"turn_index": 2, "user_input": "my energy", "session_state": d["session_state"]}).json()
    assert d2["is_complete"] and "my energy" in d2["next_turn_prompt"]


def test_sync_requires_configuration_and_limits(client):
    assert client.post("/api/v1/sync/batch", json={}).status_code == 503
    assert client.post("/api/v1/sync/forget", json={"event_ids": ["e1"]}).status_code == 503
    assert client.delete("/api/v1/sync/all").status_code == 503
    assert client.post("/api/v1/sync/forget", json={}).status_code == 422


def test_sync_rejects_uncited_inference_and_over_cap(client):
    inf = {"id": "i1", "event_id": "e1", "kind": "gap_fill", "statement": "x", "rule_id": "R-TRANSIT",
           "premise_signal_ids": [], "premise_event_ids": [], "confidence": 0.5, "status": "inferred"}
    assert client.post("/api/v1/sync/batch", json={"inferences": [inf]}).status_code == 422
    inf.update(premise_signal_ids=["s1"], confidence=0.9)
    assert client.post("/api/v1/sync/batch", json={"inferences": [inf]}).status_code == 422


def test_sync_upserts_with_user_scope_and_strips_uri(client):
    calls = []

    class FakeSB:
        configured = True

        async def upsert(self, table, rows, token, on_conflict):
            calls.append((table, rows, on_conflict))
            return len(rows)

    client.app.state.supabase = FakeSB()
    sig = {"id": "s1", "source": "photo", "kind": "exif", "t_start": 1, "t_end": 1, "t_sigma_s": 60.0,
           "uri": "content://media/1", "content_hash": "abcdef123456", "ingested_at": 5,
           "text_content": "x" * 900, "embedding": [0.1] * 384}
    j = client.post("/api/v1/sync/batch", json={"signals": [sig]}).json()
    assert j["signals"] == 1
    table, rows, conflict = next(c for c in calls if c[0] == "signals")
    assert conflict == "user_id,id" and rows[0]["user_id"] and "uri" not in rows[0]
    assert len(rows[0]["text_content"]) == 500 and rows[0]["embedding"].startswith("[0.1,")


def test_eval_endpoints(client):
    j = client.post("/api/v1/eval/replay-golden-day").json()
    assert j["pass"] is True and j["events_formed"] == 6
    sigs = client.get("/api/v1/eval/golden-signals", params={"tz_offset_min": GOLDEN_TZ_OFFSET_MIN}).json()
    assert [s["id"] for s in sigs][:2] == ["s_cal_1", "s_gps_1"] and "embedding" not in sigs[0]
    assert client.post("/api/v1/eval/robustness", params={"runs": 5}).json()["pass_rate"] == 1.0


def test_rate_limit(client):
    client.app.state.limiter.limit = 3
    codes = [client.post("/api/v1/sessions/morning_prep/turn", json={"turn_index": 0}).status_code for _ in range(5)]
    assert codes == [200, 200, 200, 429, 429]
