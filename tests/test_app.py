import pytest

from app.main import app, parse_expense


def test_valid():
    assert parse_expense(" tea ", "20")[0] == "tea"

@pytest.mark.parametrize("item,amount", [("", "1"), ("x", "-1"), ("x", "abc"), ("x", "NaN")])
def test_invalid(item, amount):
    with pytest.raises(ValueError):
        parse_expense(item, amount)

def test_bad_request():
    assert app.test_client().post("/expenses", data={}).status_code == 400
