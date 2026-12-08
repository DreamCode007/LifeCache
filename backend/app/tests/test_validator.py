from app.core.narration import template_narrative
from app.core.validator import NO_EVIDENCE, LedgerValidator as V

IDS = {"e1", "s1", "i1"}


def test_uncited_factual_sentence_is_rejected():
    out, clean, rej = V.validate_and_filter("You gave a talk. At 10:07 it began [E:e1].", IDS)
    assert out == "At 10:07 it began [E:e1]." and not clean and rej == ["You gave a talk."]


def test_unknown_id_is_rejected():
    _, clean, rej = V.validate_and_filter("It began [E:nope].", IDS)
    assert not clean and len(rej) == 1


def test_inferred_claims_must_be_qualified():
    status = {"i1": "inferred"}
    assert not V.validate_and_filter("You walked to Room 204 [I:i1].", IDS, status)[1]
    assert V.validate_and_filter("You likely walked to Room 204 [I:i1].", IDS, status)[1]


def test_contested_claims_must_acknowledge_conflict():
    status = {"e1": "contested"}
    assert not V.validate_and_filter("The photo was taken in Room 204 [E:e1].", IDS, status)[1]
    assert V.validate_and_filter("The evidence conflicts on where the photo was taken [E:e1].", IDS, status)[1]


def test_filler_and_no_evidence_notice_are_allowed():
    assert V.validate_and_filter("Sure. " + NO_EVIDENCE, IDS)[1]
    assert not V.validate_and_filter("Sure, here is a long uncited essay about your whole life.", IDS)[1]


def test_forged_citation_in_label_is_not_trusted():
    # a node label containing a fake citation can never make an unknown id valid
    assert not V.validate_and_filter("Something happened [E:forged].", {"e1"})[1]


def test_template_narration_always_passes_its_own_validator():
    nodes = [
        {"id": "e1", "t": "10:07", "label": "Final Presentation", "status": "contested", "kind": "event", "evidence": ["s1"], "conflict": "Calendar vs Audio"},
        {"id": "i1", "t": "09:26", "label": "Likely walked to Room 204", "status": "inferred", "kind": "inference"},
    ]
    text, cited = template_narrative(nodes)
    status = {"e1": "contested", "i1": "inferred"}
    out, clean, _ = V.validate_and_filter(text, {"e1", "s1", "i1"}, status)
    assert clean and out == text and cited == {"e1", "s1", "i1"}


def test_conflict_text_is_specific_to_each_node():
    nodes = [{"id": "s9", "t": "10:21", "label": "Photo captured", "status": "contested", "kind": "signal",
              "conflict": "Location trace: Room 204 vs Photo EXIF GPS: Library"}]
    text, _ = template_narrative(nodes)
    assert "(Location trace: Room 204 vs Photo EXIF GPS: Library)" in text
