from app.security import check_password


def test_variant_policy_min_15_symbol_optional():
    assert check_password("Abcdefgh1234567", 15, require_symbol=False)["ok"]
    assert not check_password("Abcdefg1234567", 15, require_symbol=False)["ok"]
