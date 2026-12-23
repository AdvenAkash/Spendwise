from uuid import uuid4

import pytest
from pydantic import ValidationError

from app.schemas import Budget, Profile, Transaction


def test_leap_month_and_thresholds():
    data = {
        "amount_minor": 1,
        "currency": "JPY",
        "period_start": "2024-02-01",
        "period_end": "2024-03-01",
    }
    assert Budget(**data).amount_minor == 1
    for patch in [
        {"thresholds": [80, 80]},
        {"thresholds": [101]},
        {"period_end": "2024-02-29"},
    ]:
        with pytest.raises(ValidationError):
            Budget.model_validate({**data, **patch})


def test_utc_and_currency_validation():
    data = {
        "account_id": uuid4(),
        "currency": "KWD",
        "category_id": uuid4(),
        "amount_minor": 1,
        "transaction_type": "income",
        "transaction_date": "2024-03-01T01:20:00+05:30",
    }
    assert Transaction(**data).transaction_date.day == 29
    for patch in [
        {"currency": "XXX"},
        {"transaction_date": "2024-01-01T10:00:00"},
        {"amount_minor": True},
        {"amount_minor": "1"},
    ]:
        with pytest.raises(ValidationError):
            Transaction.model_validate({**data, **patch})
    with pytest.raises(ValidationError):
        Profile(display_name="Person", timezone="Missing/Zone")
