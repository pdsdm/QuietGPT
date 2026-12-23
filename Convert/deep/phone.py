import argparse
import json
import subprocess
import tempfile
from pathlib import Path

BUNDLE = "com.pdsdm.quietgpt"


def devicectl(*parts):
    return subprocess.run(["xcrun", "devicectl", "device", *parts], capture_output=True, text=True)


def copy(direction, device, source, destination):
    return devicectl("copy", direction, "--device", device, "--domain-type", "appDataContainer", "--domain-identifier", BUNDLE, "--source", str(source), "--destination", str(destination))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["start", "fetch"])
    parser.add_argument("--device", required=True)
    parser.add_argument("--label", default="hundred")
    parser.add_argument("--questions", default="Convert/deep/hundred.jsonl")
    parser.add_argument("--only", default="")
    parser.add_argument("--output", default="results.jsonl")
    options = parser.parse_args()
    questions = [json.loads(line) for line in open(options.questions)]
    if options.only:
        questions = [q for q in questions if q["id"] in options.only.split(",")]
    turns = {f"{q['id']}.{n}": (q, n, text) for q in questions for n, text in enumerate(q["turns"], 1)}
    with tempfile.TemporaryDirectory() as folder:
        if options.action == "start":
            plan = Path(folder) / "speed.json"
            items = [{"id": key, "text": text, "follows": n > 1} for key, (_, n, text) in turns.items()]
            plan.write_text(json.dumps({"label": options.label, "items": items, "warm": True}))
            sent = copy("to", options.device, plan, "Documents/speed.json")
            if sent.returncode:
                raise SystemExit(sent.stderr)
            opened = devicectl("process", "launch", "--device", options.device, "--terminate-existing", BUNDLE, "--", "-lockEnabled", "NO")
            raise SystemExit(opened.stderr if opened.returncode else f"{len(items)} turns started")
        local = Path(folder) / "phone.jsonl"
        copied = copy("from", options.device, f"Documents/speed-{options.label}.jsonl", local)
        if copied.returncode:
            raise SystemExit(copied.stderr)
        rows = []
        for line in local.read_text().splitlines():
            record = json.loads(line)
            question, n, text = turns[record["id"]]
            rows.append({"id": question["id"], "turn": n, "turns": len(question["turns"]), "prompt": text, "text": record["reply"], "tools": record["tools"], "seconds": record["total"], "first": record["text"], "thermal": record["thermal"], "lowPower": record["lowPower"]})
        Path(options.output).write_text("".join(json.dumps(row, ensure_ascii=False) + "\n" for row in rows))
        print(f"{len(rows)} of {len(turns)} turns; {rows[-1]['thermal']}, low power {rows[-1]['lowPower']}")


main()
