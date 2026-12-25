import copy
import sqlite3

import pytest

from app.reference import References
from tools.build_reference import build, load, rows


def dump(path):
    db = sqlite3.connect(path)
    try:
        return list(db.iterdump())
    finally:
        db.close()


def test_d18_rebuild_matches_the_committed_file(tmp_path):
    build(tmp_path / "copy.sqlite")
    assert dump(tmp_path / "copy.sqlite") == dump(References.__init__.__defaults__[0])


@pytest.mark.parametrize("damage,message", [
    (lambda d: d["additives"].append(copy.deepcopy(d["additives"][0]) | {"id": "again"}), "already used"),
    (lambda d: d["functions"]["colour"].pop("te-IN"), "no te-IN explanation"),
    (lambda d: d["ingredients"][0].pop("source"), "missing source")])
def test_d18_bad_data_fails(damage, message):
    data = load()
    damage(data)
    with pytest.raises(ValueError, match=message):
        rows(data)


def test_lookups():
    references = References()
    assert references.by_code("331(iii)", "en-IN")["id"] == "ins-331"
    assert references.by_code("999", "en-IN") is None
    assert references.by_code("500", "en-IN") is None  # unverified
    assert references.for_item({"text": "Refined Wheat Flour (Maida) 62%", "codes": []}, "en-IN")[0]["id"] == "refined-wheat-flour"
