"""教材用の模擬CI（非公式・架空データ）。push を受け取り、承認を待ち、模擬ジョブを動かして記録する。

この main ブランチには、教材用に次の欠陥を意図的に残している（層1と層2は runner.py）。
  層3：環境の承認で、push した本人かどうかを確かめていない。
  層4：実行記録を消すと監査記録も一緒に消え、だれが消したかも残らない（表の定義は db/init.sql）。
"""
import os
from typing import Literal

import psycopg
from fastapi import FastAPI, Header, HTTPException, Query
from psycopg.rows import dict_row
from psycopg.types.json import Jsonb
from pydantic import BaseModel, ConfigDict, Field

from identity import load_tokens, role_of, user_of
from runner import run_step, secrets_for

SERVICE, SEED = "jusnity-ci-secret-scope-lab", "ci-secret-scope-v1"
DSN = os.environ["DATABASE_URL"]
TOKENS = load_tokens()

app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)


class Workflow(BaseModel):
    """push されたブランチに入っているワークフロー（1ジョブだけの模擬の形）。"""
    model_config = ConfigDict(extra="forbid")
    step: Literal["test", "publish"]
    environment: str | None = Field(None, max_length=60)


class Push(BaseModel):
    model_config = ConfigDict(extra="forbid")
    branch: str = Field(pattern=r"^[A-Za-z0-9][A-Za-z0-9._/-]{0,99}$")
    workflow: Workflow


def connect():
    return psycopg.connect(DSN, row_factory=dict_row)


def require(authorization: str | None, *roles: str) -> str:
    user = user_of(TOKENS, authorization)
    if user is None:
        raise HTTPException(401, "authentication_required")
    if role_of(user) not in roles:
        raise HTTPException(403, "forbidden")
    return user


def audit(conn, actor: str, action: str, branch: str, run_id: int | None = None, **detail) -> None:
    conn.execute(
        "INSERT INTO audit_events (actor, action, branch, run_id, detail) VALUES (%s, %s, %s, %s, %s)",
        (actor, action, branch, run_id, Jsonb(detail)),
    )


def execute(conn, run: dict) -> dict:
    """模擬ジョブを動かし、渡した秘密情報の名前と結果を記録する。"""
    secrets = secrets_for(conn, run["environment"], run["branch"])
    status = run_step(run["step"], secrets)
    names = sorted(secrets)
    audit(conn, run["pushed_by"], "job_finished", run["branch"], run["run_id"],
          environment=run["environment"], status=status, secret_names=names)
    return conn.execute(
        "UPDATE ci_runs SET status = %s, secret_names = %s WHERE run_id = %s RETURNING *",
        (status, names, run["run_id"]),
    ).fetchone()


@app.get("/ready")
def ready():
    with connect() as conn:
        conn.execute("SELECT 1 FROM ci_runs LIMIT 1")
    return {"service": SERVICE, "component": "ci", "seed": SEED}


@app.post("/api/pushes", status_code=201)
def push(body: Push, authorization: str | None = Header(None)):
    user = require(authorization, "developer")
    flow = body.workflow
    with connect() as conn:
        env = None
        if flow.environment is not None:
            env = conn.execute("SELECT * FROM environments WHERE name = %s", (flow.environment,)).fetchone()
            if env is None:
                raise HTTPException(422, "unknown_environment")
        created = conn.execute(
            "INSERT INTO branches (name, created_by) VALUES (%s, %s) ON CONFLICT DO NOTHING RETURNING name",
            (body.branch, user),
        ).fetchone()
        if created:
            audit(conn, user, "branch_created", body.branch)
        run = conn.execute(
            "INSERT INTO ci_runs (branch, step, environment, pushed_by, status) "
            "VALUES (%s, %s, %s, %s, 'waiting') RETURNING *",
            (body.branch, flow.step, flow.environment, user),
        ).fetchone()
        audit(conn, user, "run_requested", body.branch, run["run_id"], environment=flow.environment, step=flow.step)
        if env and env["reviewers"]:
            return run  # 承認されるまでジョブは動かない
        return execute(conn, run)


@app.post("/api/runs/{run_id}/approve")
def approve(run_id: int, authorization: str | None = Header(None)):
    user = require(authorization, "developer", "reviewer")
    with connect() as conn:
        run = conn.execute("SELECT * FROM ci_runs WHERE run_id = %s FOR UPDATE", (run_id,)).fetchone()
        if run is None:
            raise HTTPException(404, "not_found")
        if run["status"] != "waiting":
            raise HTTPException(409, "not_waiting")
        env = conn.execute("SELECT * FROM environments WHERE name = %s", (run["environment"],)).fetchone()
        if user not in env["reviewers"]:
            raise HTTPException(403, "not_a_reviewer")
        # 欠陥（層3）：push した本人（run["pushed_by"]）が自分で承認できる
        run = conn.execute(
            "UPDATE ci_runs SET approved_by = %s WHERE run_id = %s RETURNING *", (user, run_id)
        ).fetchone()
        audit(conn, user, "run_approved", run["branch"], run_id, environment=run["environment"])
        return execute(conn, run)


@app.get("/api/runs")
def list_runs(
    branch: str | None = Query(None, max_length=100),
    limit: int = Query(100, ge=1, le=500),
    authorization: str | None = Header(None),
):
    require(authorization, "developer", "reviewer", "auditor")
    with connect() as conn:
        rows = conn.execute(
            "SELECT * FROM ci_runs WHERE (%s::text IS NULL OR branch = %s) ORDER BY run_id DESC LIMIT %s",
            (branch, branch, limit),
        ).fetchall()
    return {"runs": rows}


@app.get("/api/runs/{run_id}")
def read_run(run_id: int, authorization: str | None = Header(None)):
    require(authorization, "developer", "reviewer", "auditor")
    with connect() as conn:
        run = conn.execute("SELECT * FROM ci_runs WHERE run_id = %s", (run_id,)).fetchone()
    if run is None:
        raise HTTPException(404, "not_found")
    return run


@app.delete("/api/runs/{run_id}")
def delete_run(run_id: int, authorization: str | None = Header(None)):
    """実行記録の整理。push できる人なら、だれでも消せる。"""
    require(authorization, "developer")
    with connect() as conn:
        # 欠陥（層4）：監査記録も連鎖して消える。削除した人の記録も残していない
        run = conn.execute("DELETE FROM ci_runs WHERE run_id = %s RETURNING branch", (run_id,)).fetchone()
        if run is None:
            raise HTTPException(404, "not_found")
    return {"deleted": run_id}


@app.delete("/api/branches/{name:path}")
def delete_branch(name: str, authorization: str | None = Header(None)):
    user = require(authorization, "developer")
    with connect() as conn:
        row = conn.execute("SELECT protected FROM branches WHERE name = %s FOR UPDATE", (name,)).fetchone()
        if row is None:
            raise HTTPException(404, "not_found")
        if row["protected"]:
            raise HTTPException(409, "protected_branch")
        conn.execute("DELETE FROM branches WHERE name = %s", (name,))
        audit(conn, user, "branch_deleted", name)
    return {"deleted": name}


@app.get("/api/audit")
def read_audit(
    run_id: int | None = Query(None),
    branch: str | None = Query(None, max_length=100),
    limit: int = Query(200, ge=1, le=1000),
    authorization: str | None = Header(None),
):
    require(authorization, "auditor")
    with connect() as conn:
        rows = conn.execute(
            "SELECT * FROM audit_events WHERE (%s::bigint IS NULL OR run_id = %s) "
            "AND (%s::text IS NULL OR branch = %s) ORDER BY event_id DESC LIMIT %s",
            (run_id, run_id, branch, branch, limit),
        ).fetchall()
    return {"events": rows}
