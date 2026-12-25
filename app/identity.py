"""デモ用トークンの照合。値は環境変数から受け取る。"""
import hmac
import os

# 利用者 → (トークンの環境変数, 役割)
USERS = {
    "dev-a": ("LAB_DEV_A_TOKEN", "developer"),
    "dev-b": ("LAB_DEV_B_TOKEN", "developer"),
    "reviewer-c": ("LAB_REVIEWER_TOKEN", "reviewer"),
    "auditor-d": ("LAB_AUDITOR_TOKEN", "auditor"),
}


def load_tokens() -> dict[str, str]:
    tokens = {user: os.environ.get(env, "").strip() for user, (env, _role) in USERS.items()}
    if not all(tokens.values()) or len(set(tokens.values())) != len(tokens):
        raise RuntimeError("demo tokens must be non-empty and different from each other")
    return tokens


def user_of(tokens: dict[str, str], authorization: str | None) -> str | None:
    """Authorization: Bearer <token> の持ち主を返す。分からなければ None。"""
    if not authorization or not authorization.startswith("Bearer "):
        return None
    given = authorization[len("Bearer "):].strip().encode("utf-8")
    found = None
    for user, token in tokens.items():
        if hmac.compare_digest(given, token.encode("utf-8")):
            found = user
    return found


def role_of(user: str) -> str:
    return USERS[user][1]
