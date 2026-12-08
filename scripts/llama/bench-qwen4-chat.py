#!/usr/bin/env python3
"""Chat-API speed benchmark for a llama.cpp router (Qwen4 presets).

Runs short chats, a code edit that repeats its input (benefits n-gram
speculation), a long-document summary and four concurrent chats. Prints a JSON
summary and appends full results to the output file.

The code-edit and summary inputs are read from a llama.cpp source checkout.
The chat prompts are mixed Polish and English on purpose.

usage: bench-qwen4-chat.py LABEL [--model NAME] [--url URL] [--llama-dir DIR] [--out FILE]
"""
import argparse
import concurrent.futures
import json
import statistics
import time
import urllib.request

CHATS = [
    "Wyjaśnij po polsku, czym różni się RAID 1 od RAID 5 i kiedy wybrać ZFS mirror. Konkretnie.",
    "Write a Python function that parses ISO-8601 durations like P1DT2H30M without external libraries, with tests.",
    "Zaplanuj tygodniowy jadłospis dla rodziny 4 osób z budżetem 400 zł. Podaj listę zakupów.",
    "Compare PostgreSQL logical replication with streaming replication for a homelab, with trade-offs.",
]


def chat(url, model, content, max_tokens):
    body = {
        "model": model,
        "messages": [{"role": "user", "content": content}],
        "max_tokens": max_tokens,
        "temperature": 0,
        "seed": 42,
        "cache_prompt": False,
        "chat_template_kwargs": {"enable_thinking": False},
    }
    req = urllib.request.Request(
        url + "/v1/chat/completions",
        data=json.dumps(body).encode(),
        headers={"Content-Type": "application/json"},
    )
    t0 = time.monotonic()
    with urllib.request.urlopen(req, timeout=1200) as resp:
        res = json.load(resp)
    t = res["timings"]
    return {
        "tg": t["predicted_per_second"],
        "pp": t["prompt_per_second"],
        "n": t["predicted_n"],
        "prompt_n": t["prompt_n"],
        "draft": t.get("draft_n"),
        "acc": t.get("draft_n_accepted"),
        "wall": time.monotonic() - t0,
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("label")
    ap.add_argument("--model", default="Qwen4-35B-A3B-UD-Q6_K_XL")
    ap.add_argument("--url", default="http://127.0.0.1:11434")
    ap.add_argument("--llama-dir", default="/opt/llama.cpp")
    ap.add_argument("--out", default="results-chat.jsonl")
    args = ap.parse_args()

    code = open(f"{args.llama_dir}/tools/server/server-http.cpp").read()[:12000]
    doc = open(f"{args.llama_dir}/docs/build.md").read()[:30000]
    edit = (
        "Below is a C++ source file. Rename every occurrence of the identifier 'res' to "
        "'response' and output the COMPLETE modified file, nothing else.\n\n" + code
    )
    summary = (
        "Summarize the following build documentation in Polish: list every backend and "
        "its key cmake flags.\n\n" + doc
    )

    def run(content, n):
        return chat(args.url, args.model, content, n)

    run("Hi", 8)  # load the model before timing
    out = {"label": args.label, "model": args.model, "chat": [], "edit": [], "sum": [], "conc": []}
    for _ in range(2):
        out["chat"] += [run(c, 400) for c in CHATS[:2]]
        out["edit"].append(run(edit, 1200))
        out["sum"].append(run(summary, 600))
        t0 = time.monotonic()
        with concurrent.futures.ThreadPoolExecutor(len(CHATS)) as ex:
            rs = list(ex.map(lambda c: run(c, 400), CHATS))
        out["conc"].append({
            "agg": sum(r["n"] for r in rs) / (time.monotonic() - t0),
            "per": statistics.median(r["tg"] for r in rs),
        })

    def med(xs, key):
        return round(statistics.median(x[key] for x in xs), 1)

    def accept(xs):
        drafted = sum(x["draft"] or 0 for x in xs)
        return round(sum(x["acc"] or 0 for x in xs) / drafted, 2) if drafted else None

    out["summary"] = {
        "label": args.label,
        "chat_tg": med(out["chat"], "tg"),
        "edit_tg": med(out["edit"], "tg"),
        "sum_tg": med(out["sum"], "tg"),
        "sum_pp": med(out["sum"], "pp"),
        "sum_prompt": out["sum"][0]["prompt_n"],
        "conc4_agg": med(out["conc"], "agg"),
        "conc4_per": med(out["conc"], "per"),
        "chat_accept": accept(out["chat"]),
        "edit_accept": accept(out["edit"]),
    }
    with open(args.out, "a") as f:
        f.write(json.dumps(out) + "\n")
    print(json.dumps(out["summary"]))


if __name__ == "__main__":
    main()
