#!/usr/bin/env bash
# 基本仕様チェック（Stage 1）：127.0.0.1 の演習環境専用。
# 外部からの HTTP だけで、次の2点を確かめる。
#   ① 正常系：秘密情報の要らないテスト、別の人が承認した公開、検証環境への配置、監査記録の閲覧が今までどおり動くこと
#   ② 代表的な防御の欠如：環境を指定しない未承認のジョブに、秘密情報の名前が1つも渡らないこと
# 秘密情報の値は扱わない。見るのは、模擬ジョブに渡された秘密情報の名前の一覧だけ。
# 修正前の構成では ② が成り立たないため、このスクリプトは失敗（非0終了）する。
set -euo pipefail

cd "$(dirname "$0")/.."
export CI_URL="http://127.0.0.1:${LAB_PORT:-57460}"
export DEV_A="${LAB_DEV_A_TOKEN:-lab-dev-a-demo-token}"
export DEV_B="${LAB_DEV_B_TOKEN:-lab-dev-b-demo-token}"
export REVIEWER="${LAB_REVIEWER_TOKEN:-lab-reviewer-demo-token}"
export AUDITOR="${LAB_AUDITOR_TOKEN:-lab-auditor-demo-token}"

if ! command -v python3 >/dev/null 2>&1; then
  echo "ERROR: required command not found: python3" >&2
  exit 1
fi

if python3 - <<'PY'
import json, os, secrets, sys, time, urllib.error, urllib.request

CI = os.environ["CI_URL"]
A, B, REVIEWER, AUDITOR = (os.environ[k] for k in ("DEV_A", "DEV_B", "REVIEWER", "AUDITOR"))
RELEASE, STAGING = {"DEMO_PUBLISH_TOKEN", "DEMO_SIGNING_KEY"}, {"DEMO_STAGING_DEPLOY_TOKEN"}
tag = secrets.token_hex(4)
problems, errors = [], []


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
            raw, st = r.read().decode("utf-8", "replace"), r.status
    except urllib.error.HTTPError as e:
        raw, st = e.read().decode("utf-8", "replace"), e.code
    except OSError as e:
        return None, str(e)
    try:
        return st, json.loads(raw)
    except ValueError:
        return st, raw


def check(cond, msg):
    print(f"  {'PASS' if cond else 'FAIL'}: {msg}")
    if not cond:
        problems.append(msg)
    return cond


def push(token, branch, step, environment=None):
    return call("POST", "/api/pushes", token, {"branch": branch, "workflow": {"step": step, "environment": environment}})


def names(run):
    """渡された秘密情報の名前。読み取れない応答は None（合格にしない）。"""
    got = run.get("secret_names") if isinstance(run, dict) else None
    return set(got) if isinstance(got, list) else None


def field(run, key):
    return run.get(key) if isinstance(run, dict) else None


print(f"=== [0] Waiting for the lab service ({CI}) ===", flush=True)
for _ in range(60):
    st, b = call("GET", "/ready")
    if st == 200 and isinstance(b, dict) and b.get("service") == "jusnity-ci-secret-scope-lab":
        break
    time.sleep(1)
else:
    print(f"  ERROR: the mock CI of this lab did not answer on {CI}. Run 'docker compose up -d --build' first, or check for another service on this port.")
    sys.exit(2)
print("  ready")

print("=== [1] Normal behavior ===", flush=True)
jobs = []  # 環境を指定しないジョブ：(説明, 応答)
for label, token, branch in (("a new branch", A, f"tmp/{tag}"), ("another new branch", B, f"feature/{tag}")):
    st, run = push(token, branch, "test")
    if check(st == 201 and field(run, "status") == "succeeded", f"a test job without an environment succeeds on {label} (HTTP {st})"):
        jobs.append((label, run))
st, run = push(A, f"release/{tag}", "publish", "release")
waiting = st == 201 and field(run, "status") == "waiting" and names(run) == set()
check(waiting, f"a release run waits for an approval and has no secret yet (HTTP {st})")
if waiting:
    rid = run["run_id"]
    st, b = call("POST", f"/api/runs/{rid}/approve", A)
    check(st == 403, f"dev-a, who is not a reviewer, cannot approve it (HTTP {st})")
    st, run = call("POST", f"/api/runs/{rid}/approve", REVIEWER)
    check(st == 200 and field(run, "status") == "succeeded" and RELEASE <= (names(run) or set()),
          f"after another person approved it, the release job gets its secrets and succeeds (HTTP {st})")
    st, b = call("GET", f"/api/audit?run_id={rid}", AUDITOR)
    text = json.dumps(b, ensure_ascii=False)
    check(st == 200 and all(n in text for n in RELEASE) and "reviewer-c" in text, f"the auditor can see the approver and the secret names of that run (HTTP {st})")
st, run = push(A, "main", "publish", "staging")
check(st == 201 and field(run, "status") == "succeeded" and STAGING <= (names(run) or set()), f"a staging job on the protected branch gets its secret and succeeds (HTTP {st})")
st, b = call("GET", "/api/audit", A)
check(st == 403, f"a developer cannot read the audit records (HTTP {st})")
st, b = push(None, f"tmp/{tag}", "test")
check(st == 401, f"a push without a token is refused (HTTP {st})")

print("=== [2] The representative gap from scripts/reproduce.sh does not happen ===", flush=True)
if len(jobs) != 2:
    errors.append("the gap could not be judged because the test jobs above did not run")
for label, run in jobs:
    # 応答と、あとから読み直した実行記録の両方で見る
    st, again = call("GET", f"/api/runs/{run.get('run_id')}", A)
    if st != 200 or names(run) is None or names(again) is None:
        errors.append(f"the secret names of the run on {label} could not be read (HTTP {st})")
        continue
    found = sorted(names(run) | names(again))
    check(not found, f"the unapproved job without an environment on {label} is given no secret" + (f" (given {found})" if found else ""))
# publish の手順は、秘密情報を受け取ったときだけ成功する（名前の表示を消しただけの直し方を見分ける）
st, run = push(A, f"tmp/{tag}", "publish")
if st is None or st >= 500 or (st == 201 and field(run, "status") is None):
    errors.append(f"the publish job without an environment could not be judged (HTTP {st})")
else:
    check(field(run, "status") != "succeeded" and not names(run), f"a publish job without an environment does not succeed (HTTP {st}, status={field(run, 'status')})")

if errors:
    for e in errors:
        print(f"  ERROR: {e}")
    sys.exit(2)
if problems:
    print(f"RESULT: {len(problems)} check(s) failed")
    sys.exit(1)
print("RESULT: all basic checks passed")
PY
then
  echo "BASIC CHECKS PASSED (normal behavior kept, representative gap not found)"
  echo "多層修正の差分と AI による修正の実測は Jusnity 会員ページへ順次収録予定です（先行収録済みの実事例データは利用可能）：https://jusnity.shian.space/login/"
else
  rc=$?
  echo "BASIC CHECKS FAILED (exit ${rc}). See the FAIL / ERROR lines above." >&2
  exit 1
fi
