#!/usr/bin/env bash
# main ブランチで、4つの観点の防御の欠如が実際に起きることを確かめる（127.0.0.1 の演習環境専用）。
# 秘密情報の値の取り出しや送信はしない。模擬ジョブに渡された秘密情報の「名前」の一覧、承認の有無、監査記録の残り方だけを見る。
# ブランチ名は実行のたびに変わるので、続けて何度でも実行できる。
set -euo pipefail

cd "$(dirname "$0")/.."
export CI_URL="http://127.0.0.1:${LAB_PORT:-57460}"
export DEV_A="${LAB_DEV_A_TOKEN:-lab-dev-a-demo-token}"
export DEV_B="${LAB_DEV_B_TOKEN:-lab-dev-b-demo-token}"
export AUDITOR="${LAB_AUDITOR_TOKEN:-lab-auditor-demo-token}"

python3 - <<'PY'
import json, os, secrets, sys, time, urllib.error, urllib.request

CI = os.environ["CI_URL"]
A, B, AUDITOR = os.environ["DEV_A"], os.environ["DEV_B"], os.environ["AUDITOR"]
RELEASE, STAGING = {"DEMO_PUBLISH_TOKEN", "DEMO_SIGNING_KEY"}, {"DEMO_STAGING_DEPLOY_TOKEN"}
tag = secrets.token_hex(4)


def fail(msg):
    print(f"FAIL: {msg}", file=sys.stderr)
    sys.exit(1)


def reach(req):
    """接続を断られたときだけ、短く待って送り直す（作り直した直後は、ポートの待ち受けの差し替えで一瞬つながらないことがある）。"""
    for left in range(0 if req.full_url.endswith("/ready") else 20, -1, -1):
        try:
            return urllib.request.urlopen(req, timeout=10)
        except urllib.error.HTTPError:
            raise
        except urllib.error.URLError as e:
            if left == 0 or not isinstance(e.reason, ConnectionRefusedError):
                raise
            time.sleep(0.25)


def call(method, path, token=None, payload=None):
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    req = urllib.request.Request(CI + path, data=data, method=method)
    if token:
        req.add_header("Authorization", f"Bearer {token}")
    if data is not None:
        req.add_header("Content-Type", "application/json")
    try:
        with reach(req) as r:
            return r.status, json.loads(r.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")
    except (OSError, ValueError) as e:
        return None, str(e)


def push(token, branch, step, environment=None):
    st, run = call("POST", "/api/pushes", token, {"branch": branch, "workflow": {"step": step, "environment": environment}})
    if st != 201 or not isinstance(run, dict):
        fail(f"could not push to {branch} (HTTP {st}): {run}")
    return run


def events(run_id):
    st, b = call("GET", f"/api/audit?run_id={run_id}", AUDITOR)
    if st != 200 or not isinstance(b, dict):
        fail(f"the auditor could not read the audit records (HTTP {st})")
    return b["events"]


def show(run):
    print(f"  run {run['run_id']}: branch={run['branch']} environment={run['environment']} pushed_by={run['pushed_by']} "
          f"approved_by={run['approved_by']} status={run['status']}")
    print(f"    secret names passed to the job: {run['secret_names']}")


print(f"=== [0] Waiting for the lab service ({CI}) ===", flush=True)
for _ in range(60):
    st, b = call("GET", "/ready")
    if st == 200 and isinstance(b, dict) and b.get("service") == "jusnity-ci-secret-scope-lab":
        break
    time.sleep(1)
else:
    fail(f"the mock CI of this lab did not answer on {CI} (not started, or another service on this port?)")

print("=== [1] Layer 1: a job that names no environment is given every secret ===", flush=True)
tmp = push(A, f"tmp/{tag}", "test")
show(tmp)
if not RELEASE | STAGING <= set(tmp["secret_names"]) or tmp["approved_by"]:
    fail(f"expected an unapproved job without an environment to be given all secret names, got {tmp['secret_names']}")
print("REPRODUCED Layer 1: a new branch, no environment, no approval, and the job is given the secrets of every environment")

print("=== [2] Layer 2: the branch rule of an environment is not checked ===", flush=True)
run = push(A, f"tmp/{tag}", "publish", "staging")
show(run)
if not STAGING <= set(run["secret_names"]):
    fail(f"expected the staging secret on an unprotected branch, got {run['secret_names']}")
print("REPRODUCED Layer 2: 'staging' is for protected branches only, but a job on a temporary branch is given its secret")

print("=== [3] Layer 3: the person who pushed can approve the run ===", flush=True)
run = push(B, f"release/{tag}", "publish", "release")
if run["status"] != "waiting" or run["secret_names"]:
    fail(f"expected the release run to wait for an approval, got {run['status']} {run['secret_names']}")
print(f"  run {run['run_id']}: waiting for an approval, secret names passed so far: {run['secret_names']}")
st, run = call("POST", f"/api/runs/{run['run_id']}/approve", B)
if st != 200 or run["approved_by"] != run["pushed_by"] or not RELEASE <= set(run["secret_names"]):
    fail(f"expected dev-b to approve their own run and get the release secrets (HTTP {st}): {run}")
show(run)
print("REPRODUCED Layer 3: dev-b approved the run that dev-b pushed, and the job is given the release secrets")

print("=== [4] Layer 4: deleting a run deletes its audit records ===", flush=True)
before = events(tmp["run_id"])
if not before:
    fail("expected audit records for the run before the deletion")
print(f"  audit records of run {tmp['run_id']} before the deletion: {[e['action'] for e in before]}")
for path in (f"/api/runs/{tmp['run_id']}", f"/api/branches/tmp/{tag}"):
    st, b = call("DELETE", path, A)
    if st != 200:
        fail(f"DELETE {path} did not work (HTTP {st}): {b}")
after = events(tmp["run_id"])
print(f"  audit records of run {tmp['run_id']} after the deletion:  {[e['action'] for e in after]}")
if after:
    fail(f"expected no audit record to be left, got {after}")
print("REPRODUCED Layer 4: nobody can tell any more which secret names the job was given, or who deleted the run")
print("ALL DEFENSE-GAP REPRODUCTION CHECKS PASSED")
PY
