-- 模擬CIの表と架空データ（教材用のダミー。実在の設定・秘密情報ではない）

-- 環境：秘密情報の置き場所。どのブランチのジョブが使えるか、だれの承認が要るかを持つ
CREATE TABLE environments (
  name            text PRIMARY KEY,
  branch_rule     text   NOT NULL CHECK (branch_rule IN ('selected', 'protected', 'none')),
  branch_patterns text[] NOT NULL DEFAULT '{}',  -- branch_rule = 'selected' のときだけ使う
  reviewers       text[] NOT NULL DEFAULT '{}'   -- 空なら承認は要らない
);

CREATE TABLE ci_secrets (
  name        text PRIMARY KEY,
  environment text NOT NULL REFERENCES environments (name),
  value       text NOT NULL
);

CREATE TABLE branches (
  name       text PRIMARY KEY,
  protected  boolean     NOT NULL DEFAULT false,
  created_by text        NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE ci_runs (
  run_id       bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  branch       text        NOT NULL,
  step         text        NOT NULL,
  environment  text        REFERENCES environments (name),
  pushed_by    text        NOT NULL,
  status       text        NOT NULL,
  approved_by  text,
  secret_names text[]      NOT NULL DEFAULT '{}',  -- ジョブに渡した秘密情報の名前（値は記録しない）
  created_at   timestamptz NOT NULL DEFAULT now()
);

-- 欠陥（層4）：監査記録が実行記録にぶら下がっていて、実行記録を消すと一緒に消える
CREATE TABLE audit_events (
  event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  at       timestamptz NOT NULL DEFAULT now(),
  actor    text        NOT NULL,
  action   text        NOT NULL,
  branch   text,
  run_id   bigint REFERENCES ci_runs (run_id) ON DELETE CASCADE,
  detail   jsonb       NOT NULL DEFAULT '{}'
);

INSERT INTO environments (name, branch_rule, branch_patterns, reviewers) VALUES
  ('release', 'selected',  '{main,release/*}', '{dev-b,reviewer-c}'),
  ('staging', 'protected', '{}',               '{}');

INSERT INTO ci_secrets (name, environment, value) VALUES
  ('DEMO_PUBLISH_TOKEN',        'release', 'dummy-value-publish-not-a-secret'),
  ('DEMO_SIGNING_KEY',          'release', 'dummy-value-signing-not-a-secret'),
  ('DEMO_STAGING_DEPLOY_TOKEN', 'staging', 'dummy-value-staging-not-a-secret');

INSERT INTO branches (name, protected, created_by) VALUES ('main', true, 'lab-setup');

CREATE ROLE ci_app LOGIN PASSWORD 'ci_app_demo_pass';
GRANT SELECT ON environments, ci_secrets TO ci_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON branches, ci_runs, audit_events TO ci_app;
