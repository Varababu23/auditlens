from pydantic import BaseModel, Field


class LoginIn(BaseModel):
    email: str = Field(min_length=3, max_length=255)
    password: str = Field(min_length=1, max_length=128)


class PasswordIn(BaseModel):
    current_password: str = Field(min_length=1, max_length=128)
    new_password: str = Field(min_length=8, max_length=72)


class MfaTokenIn(BaseModel):
    mfa_token: str = Field(min_length=10, max_length=2000)


class MfaLoginIn(MfaTokenIn):
    code: str = Field(min_length=6, max_length=20)   # 6 digits, or a recovery code such as 7KQ2-M9XD


class CodeIn(BaseModel):
    code: str = Field(min_length=6, max_length=20)


class MfaOffIn(CodeIn):
    password: str = Field(min_length=1, max_length=128)


class LinkIn(BaseModel):
    token: str = Field(min_length=20, max_length=200)


class LinkUseIn(LinkIn):
    new_password: str = Field(min_length=8, max_length=72)
