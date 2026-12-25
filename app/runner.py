"""模擬ジョブの実行器。シェルの実行も外部への通信もしない。

ジョブに渡す秘密情報を決め、決められた2種類の手順（test / publish）のまねをするだけ。
呼び出し元が記録・表示するのは、渡した秘密情報の名前だけで、値はどこにも出さない。

この main ブランチには、教材用に次の欠陥を意図的に残している。
  層1：ジョブが指定した環境を見ずに、保管している秘密情報をすべて渡している。
  層2：環境に決めてある「使えるブランチ」の規則を確かめていない。
"""


def secrets_for(conn, environment: str | None, branch: str) -> dict[str, str]:
    """ジョブに渡す秘密情報（名前 → 値）を返す。"""
    # 欠陥（層1）：environment で絞り込んでいない
    # 欠陥（層2）：environments.branch_rule と branch を比べていない
    rows = conn.execute("SELECT name, value FROM ci_secrets ORDER BY name").fetchall()
    return {row["name"]: row["value"] for row in rows}


def run_step(step: str, secrets: dict[str, str]) -> str:
    """test は秘密情報なしで成功する。publish（公開のまね）は秘密情報が無ければ失敗する。"""
    if step == "publish" and not secrets:
        return "failed"
    return "succeeded"
