from datetime import UTC, date
from typing import Annotated, Literal
from uuid import UUID
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from pydantic import (
    AwareDatetime,
    BaseModel,
    ConfigDict,
    EmailStr,
    Field,
    SecretStr,
    field_validator,
    model_validator,
)

Currency = Literal["INR", "USD", "EUR", "JPY", "KWD"]
Kind = Literal["expense", "income", "transfer"]
Name = Annotated[str, Field(min_length=1, max_length=80)]
Positive = Annotated[int, Field(strict=True, gt=0, le=2**63 - 1)]


class Input(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)


class Login(Input):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=False)
    email: EmailStr
    password: SecretStr = Field(min_length=12, max_length=128)


class Profile(Input):
    display_name: Name
    timezone: str = "Asia/Kolkata"
    default_currency: Currency = "INR"

    @field_validator("timezone")
    @classmethod
    def valid_zone(cls, v):
        try:
            ZoneInfo(v)
        except (ValueError, ZoneInfoNotFoundError):
            raise ValueError("Invalid timezone") from None
        return v


class Register(Login, Profile):
    pass


class Refresh(Input):
    refresh_token: SecretStr = Field(min_length=32, max_length=1024)


class Display(Input):
    name: Name
    icon: Name = "other"
    color: int = Field(0xFF4F46E5, ge=0, le=0xFFFFFFFF, strict=True)
    is_archived: bool = False


class Account(Display):
    account_type: Literal["cash", "bank", "savings", "wallet", "creditCard"]
    currency: Currency
    opening_balance_minor: int = Field(0, strict=True, ge=-(2**63), le=2**63 - 1)


class Category(Display):
    transaction_type: Literal["income", "expense"]
    sort_order: int = Field(0, ge=0, lt=2**31)


class Money(Input):
    currency: Currency
    amount_minor: Positive


class Budget(Money):
    category_id: UUID | None = None
    period_start: date
    period_end: date
    thresholds: list[Annotated[int, Field(strict=True, ge=1, le=100)]] = Field(
        default_factory=list, max_length=100
    )

    @model_validator(mode="after")
    def monthly(self):
        d = self.period_start
        if (
            d.day != 1
            or self.period_end != date(d.year + d.month // 12, d.month % 12 + 1, 1)
            or len(set(self.thresholds)) != len(self.thresholds)
        ):
            raise ValueError("Invalid budget")
        return self


class Rule(Money):
    account_id: UUID
    category_id: UUID
    transaction_type: Literal["income", "expense"]
    frequency: Literal["daily", "weekly", "monthly", "quarterly", "yearly"]
    start_date: date
    next_due_date: date
    end_date: date | None = None
    is_active: bool = True
    reminder: bool = False

    @model_validator(mode="after")
    def ordered(self):
        if (
            self.next_due_date < self.start_date
            or self.end_date
            and self.end_date < self.start_date
        ):
            raise ValueError("Invalid dates")
        return self


class Transaction(Money):
    account_id: UUID
    destination_account_id: UUID | None = None
    category_id: UUID | None = None
    transaction_type: Kind
    transaction_date: AwareDatetime
    title: str | None = Field(None, max_length=100)
    notes: str | None = Field(None, max_length=1000)
    payment_method: str | None = Field(None, max_length=40)
    tags: list[Annotated[str, Field(min_length=1, max_length=32)]] = Field(
        default_factory=list, max_length=12
    )
    recurring_rule_id: UUID | None = None
    occurrence_date: date | None = None

    @model_validator(mode="after")
    def valid(self):
        if len({tag.casefold() for tag in self.tags}) != len(self.tags):
            raise ValueError("Duplicate tag")
        transfer = self.transaction_type == "transfer"
        if (
            transfer != (self.destination_account_id is not None)
            or transfer == (self.category_id is not None)
            or self.destination_account_id == self.account_id
            or (self.recurring_rule_id is None) != (self.occurrence_date is None)
            or transfer
            and self.recurring_rule_id
        ):
            raise ValueError("Invalid posting")
        self.transaction_date = self.transaction_date.astimezone(UTC)
        return self
