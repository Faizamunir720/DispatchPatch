from pydantic import BaseModel, ConfigDict, Field
from typing import Literal


class Strict(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)


class Login(Strict):
    user: str = Field(min_length=1, max_length=32)
    password: str = Field(min_length=1, max_length=128)


class Command(Strict):
    key: str = Field(pattern=r"^[\w.-]{1,80}$")
    action: Literal[
        "incident",
        "approve",
        "deny",
        "accept",
        "reject",
        "handover",
        "confirm",
        "refuse",
        "deliver",
        "collect",
        "return",
        "arrive",
        "advance",
        "create",
        "read",
        "resume",
    ]
    target: str = Field(max_length=100)
    version: int = Field(default=0, ge=0)
    reason: Literal[
        "",
        "RIDER_UNAVAILABLE",
        "HANDOVER_REQUIRED",
        "CUSTOMER_UNAVAILABLE",
        "RESCHEDULE",
        "INCORRECT_ADDRESS",
        "COD_UNPAID",
        "REFUSED",
        "FAILED_ATTEMPT",
        "CAPACITY",
        "DECLINED",
    ] = ""
    proof: str = Field(default="", max_length=32)
    collected: bool = False
    start: int = Field(default=900, ge=600, le=1140)
    end: int = Field(default=1020, ge=600, le=1140)
    minutes: int = Field(default=5, ge=1, le=540)
    node: str = ""
    parcels: list[str] = []
    cod: int = Field(default=900, ge=0, le=100000)
    units: int = Field(default=1, ge=1, le=8)
    customer: str = ""
    rider: str = ""


class Call(Strict):
    why: str = Field(default="", max_length=320)
    tool: str = Field(max_length=60, pattern="^[a-z_]+$")
    case: str
    version: int


class Result(Strict):
    ok: bool
    code: str
    data: dict = {}
