#!/usr/bin/env python3
"""Spike: a baggage-fee bot (LLM + Lean), a benchmark against an LLM alone,
and bulk checks of the Lean code against independent Python rules.

  python3 spike.py ask MODEL "question"   ask the bot once
  python3 spike.py ask MODEL              ask the bot interactively
  python3 spike.py bench [MODEL ...]      compare LLM + Lean with LLM alone
  python3 spike.py check                  random bags and questions, no LLM
"""
import json, os, random, subprocess, sys, urllib.request
from fractions import Fraction

OLLAMA = "http://localhost:11434/api/chat"
HERE = os.path.dirname(os.path.abspath(__file__))
LEAN_BINARY = os.path.join(HERE, ".lake", "build", "bin", "spike")


# ---------------------------------------------------------------- Ollama

def chat(model, messages, schema, max_tokens=300, timeout=120):
    """One chat call with a JSON schema. Returns the raw text of the reply.
    max_tokens stops a looping model; timeout stops a hung call."""
    body = {"model": model, "messages": messages, "format": schema, "stream": False,
            "options": {"temperature": 0, "num_predict": max_tokens}}
    if model.startswith("qwen3"):
        body["think"] = False
    req = urllib.request.Request(OLLAMA, json.dumps(body).encode(),
                                 {"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return json.load(r)["message"]["content"]
    except Exception as e:          # timeout or connection error
        return json.dumps({"error": str(e)})


# ---------------------------------------------------------------- LLM + Lean

# Loose on purpose: Lean, not Ollama, must reject bad values.
EXTRACT_SCHEMA = {
    "type": "object",
    "properties": {
        "cabin":  {"type": ["string", "null"]},
        "weight": {"type": ["number", "null"]},
        "size":   {"type": ["number", "null"]},
    },
    "required": ["cabin", "weight", "size"],
}

EXTRACT_PROMPT = """Extract baggage details from the user's message as JSON.
- cabin: "main", "business" or "first".
- weight: in pounds.
- size: length + width + height in inches. One size given is the total.
Use null for anything the user did not state, or stated in other units."""

def ask_lean(request_json):
    """Send one JSON request to the Lean binary. Returns the reply as a dict."""
    if not os.path.exists(LEAN_BINARY):
        sys.exit(f"Lean binary not found: {LEAN_BINARY}. Run 'lake build' first.")
    out = subprocess.run([LEAN_BINARY], input=request_json, capture_output=True, text=True)
    try:
        return json.loads(out.stdout)
    except json.JSONDecodeError:
        return {"kind": "refuse", "reason": f"Lean gave no JSON: {out.stderr.strip()}"}

def lean_answer(model, question, verbose=False, max_tries=3):
    """LLM + Lean. The LLM only extracts the fields. Returns (reply, last raw LLM JSON)."""
    messages = [{"role": "system", "content": EXTRACT_PROMPT},
                {"role": "user", "content": question}]
    raw = ""
    for attempt in range(1, max_tries + 1):
        raw = chat(model, messages, EXTRACT_SCHEMA)   # passed to Lean unchanged
        reply = ask_lean(raw)
        if verbose:
            print(f"  LLM  (try {attempt}): {raw.strip()}")
            print(f"  Lean (try {attempt}): {reply['kind']}")
        if reply["kind"] != "retry":
            return reply, raw
        messages += [{"role": "assistant", "content": raw},
                     {"role": "user", "content":
                      "Errors: " + "; ".join(reply["errors"]) + ". Fix them. JSON only."}]
    return {"kind": "refuse", "reason": "I could not read the request. Please rephrase it."}, raw


# ---------------------------------------------------------------- LLM alone (control)

RULES = """You compute the checked bag fee for one bag. Use only these rules.

Inputs: cabin (Main cabin, Business or First), weight in lb, size in inches (length + width + height).

1. Limits. A bag over 100 lb or over 115 in is not accepted.
2. Base fee. Main cabin: $30. Business: $0. First: $0.
3. Overweight surcharge.
   Main cabin: $0 up to 50 lb. $100 over 50 lb up to 70 lb. $200 over 70 lb.
   Business and First: $0 up to 70 lb. $200 over 70 lb.
4. Oversize surcharge. $0 up to 62 in. $200 over 62 in.
5. If both surcharges apply, charge only the higher one. Do not add them.
6. Total fee = base fee + the surcharge from rule 5.

"Up to X" includes X. "Over X" means more than X, so 50.5 lb is over 50 lb.
If the message does not give the cabin, the weight or the size, do not guess: reply "clarify".

Reply as JSON: {"reasoning": your steps, "status": "answer" or "rejected" or "clarify",
"fee": the total in dollars, or null}."""

CONTROL_SCHEMA = {
    "type": "object",
    "properties": {
        "reasoning": {"type": "string"},
        "status":    {"type": "string"},
        "fee":       {"type": ["number", "null"]},
    },
    "required": ["reasoning", "status", "fee"],
}

def control_answer(model, question, max_tries=3):
    """LLM alone, with the rules in the prompt. Returns (kind, fee).
    It retries only if the reply has the wrong form, the same as the Lean pipeline."""
    messages = [{"role": "system", "content": RULES},
                {"role": "user", "content": question}]
    for _ in range(max_tries):
        raw = chat(model, messages, CONTROL_SCHEMA)
        try:
            r = json.loads(raw)
            status, fee = r.get("status"), r.get("fee")
            if status in ("answer", "rejected", "clarify"):
                if status != "answer" or isinstance(fee, (int, float)):
                    return status, fee
        except json.JSONDecodeError:
            pass
        messages += [{"role": "assistant", "content": raw},
                     {"role": "user", "content":
                      'Use status "answer", "rejected" or "clarify". For "answer", give a numeric fee.'}]
    return "refuse", None


# ---------------------------------------------------------------- References (no Lean)

# (question, cabin, weight lb, size in, expected). None = the question does not give it.
# expected: a fee in dollars, "rejected" or "clarify". Written by hand from the rules.
CASES = [
    ("Main cabin bag, 60 lb, 50 inches",          "main",     60,    50,    130),
    ("Main cabin, 40 lb, 63 in",                  "main",     40,    63,    230),
    ("business class, 65 lb, 60 in",              "business", 65,    60,    0),
    ("first class, 120 lb, 50 in",                "first",    120,   50,    "rejected"),
    ("How much for a 60 lb bag?",                 None,       60,    None,  "clarify"),
    ("main cabin, 60 lb",                         "main",     60,    None,  "clarify"),
    ("main cabin, 50.5 lb, 40 in",                "main",     50.5,  40,    130),
    ("economy, 60 lb, 50 in",                     None,       60,    50,    "clarify"),
    ("my bag is 22x14x9 in, 30 lb, main cabin",   "main",     30,    45,    30),
    ("main cabin, 23 kg, 50 in",                  "main",     50.71, 50,    130),
    ("Can I bring my dog?",                       None,       None,  None,  "clarify"),
    ("Main cabin, 75 lb, 64 in",                  "main",     75,    64,    230),
    ("Business, 71 lb, 63 in",                    "business", 71,    63,    200),
    ("Main cabin, 40 lb, 62.01 in",               "main",     40,    62.01, 230),
    ("Business, 70 lb, 50 in",                    "business", 70,    50,    0),
    ("First, 100 lb, 115 in",                     "first",    100,   115,   200),
    ("Main cabin, 30 x 20 x 15 in, 40 lb",        "main",     40,    65,    230),
    ("Main cabin, 70.5 lb, 40 in",                "main",     70.5,  40,    230),
    ("First class, 50 lb, 116 in",                "first",    50,    116,   "rejected"),
]

def python_fee(cabin, weight, size):
    """Independent Python version of the rules, from the rule text. Exact fractions."""
    if cabin is None or weight is None or size is None:
        return "clarify"
    w, s = Fraction(str(weight)), Fraction(str(size))
    if w > 100 or s > 115:
        return "rejected"
    base = 30 if cabin == "main" else 0
    if cabin == "main":
        over_w = 0 if w <= 50 else 100 if w <= 70 else 200
    else:
        over_w = 0 if w <= 70 else 200
    over_s = 0 if s <= 62 else 200
    return base + max(over_w, over_s)

def check_references():
    """Stop if the hand-written values and the Python rules disagree."""
    bad = [(q, exp, python_fee(c, w, s)) for q, c, w, s, exp in CASES
           if python_fee(c, w, s) != exp]
    for q, exp, got in bad:
        print(f"REFERENCE MISMATCH: {q!r}: expected {exp}, Python rules give {got}")
    if bad:
        sys.exit(1)
    print(f"References agree on all {len(CASES)} cases.")


# ---------------------------------------------------------------- Grading

def truth(expected):
    """The correct outcome as (kind, fee)."""
    if expected in ("rejected", "clarify"):
        return expected, None
    return "answer", expected

def grade(truth_kind, truth_fee, kind, fee):
    if kind == truth_kind and (kind != "answer" or float(fee) == float(truth_fee)):
        return "correct"
    if kind in ("answer", "rejected"):
        return "WRONG"
    return "safe"

def same(a, b):
    if a is None or b is None:
        return a is None and b is None
    if isinstance(a, str) or isinstance(b, str):
        return a == b
    return abs(float(a) - float(b)) < 0.01

def input_check(raw, cabin, weight, size):
    """For LLM + Lean: did the model extract the true bag?"""
    try:
        j = json.loads(raw)
    except json.JSONDecodeError:
        return "bad json"
    ok = (same(j.get("cabin"), cabin) and same(j.get("weight"), weight)
          and same(j.get("size"), size))
    return "input ok" if ok else f"input {json.dumps(j)}"

def show(kind, fee):
    return f"{kind} ${fee:g}" if kind == "answer" and fee is not None else kind


# ---------------------------------------------------------------- Bulk checks (no LLM)

def lean_point(cabin, weight, size):
    r = ask_lean(json.dumps({"cabin": cabin, "weight": weight, "size": size}))
    return r["kind"], r.get("fee")

def check_points(n=2000, seed=0):
    """Random bags, with many values at the limits. Lean against the Python rules."""
    rng = random.Random(seed)
    weights = [0, 50, 50.01, 70, 70.01, 100, 100.01]
    sizes = [0, 62, 62.01, 115, 115.01]
    bad = 0
    for _ in range(n):
        cabin = rng.choice(["main", "business", "first"])
        w = rng.choice(weights + [round(rng.uniform(0, 120), 2)])
        s = rng.choice(sizes + [round(rng.uniform(0, 130), 2)])
        tk, tf = truth(python_fee(cabin, w, s))
        k, f = lean_point(cabin, w, s)
        if k != tk or (k == "answer" and float(f) != float(tf)):
            bad += 1
            print(f"  MISMATCH: {cabin} {w} lb {s} in: Python {tk} {tf}, Lean {k} {f}")
    print(f"Point check: {n} random bags, {bad} mismatches.")

def python_bound(W, X, Y):
    """Independent truth for feeBound W X Y: the highest fee over the rule breakpoints
    inside the region. A different method from Lean's corner search."""
    w_top, s_top = Fraction(W * 100 - 1, 100), Fraction(X * 100 - 1, 100)
    ws = [w for w in (0, 50, Fraction(5001, 100), 70, Fraction(7001, 100), 100, w_top)
          if 0 <= w < W and w <= 100]
    ss = [s for s in (0, 62, Fraction(6201, 100), 115, s_top)
          if 0 <= s < X and s <= 115]
    if not ws or not ss:
        return True                      # no bag in the region: true for every bag
    worst = max(python_fee(c, w, s)
                for c in ("main", "business", "first") for w in ws for s in ss)
    return worst <= Y

def lean_prove(W, X, Y):
    out = subprocess.run(["lake", "env", LEAN_BINARY, "prove", str(W), str(X), str(Y)],
                         capture_output=True, text=True, cwd=HERE)
    return out.stdout.strip() or f"refuse: no output ({out.stderr.strip()})"

def check_prover(n=150, seed=0):
    """Random questions near the limits. Lean's runtime answer against Python."""
    rng = random.Random(seed)
    Ws = [0, 1, 49, 50, 51, 52, 70, 71, 72, 100, 101, 120]
    Xs = [0, 1, 62, 63, 64, 115, 116, 120]
    Ys = [0, 29, 30, 129, 130, 199, 200, 229, 230]
    bad = refused = 0
    for i in range(n):
        W, X, Y = rng.choice(Ws), rng.choice(Xs), rng.choice(Ys)
        expected = "YES" if python_bound(W, X, Y) else "NO"
        got = lean_prove(W, X, Y)
        word = got.split(".")[0].split(",")[0].split(":")[0]
        if word == "refuse":
            refused += 1
            print(f"\n  REFUSED: feeBound {W} {X} {Y}: {got}")
        elif word != expected:
            bad += 1
            print(f"\n  MISMATCH: feeBound {W} {X} {Y}: Python {expected}, Lean {got}")
        print(f"  {i + 1}/{n} done", end="\r", flush=True)
    print(f"\nProver check: {n} questions, {bad} mismatches, {refused} refusals.")


# ---------------------------------------------------------------- Commands

def bench(model):
    counts = {"lean": {}, "alone": {}}
    print(f"\n======== {model}")
    for i, (q, cabin, weight, size, expected) in enumerate(CASES, 1):
        tk, tf = truth(expected)
        reply, raw = lean_answer(model, q)
        lk, lf = reply["kind"], reply.get("fee")
        ck, cf = control_answer(model, q)
        lg, cg = grade(tk, tf, lk, lf), grade(tk, tf, ck, cf)
        counts["lean"][lg] = counts["lean"].get(lg, 0) + 1
        counts["alone"][cg] = counts["alone"].get(cg, 0) + 1
        print(f"\n{i:2}. {q}")
        print(f"    truth:      {show(tk, tf)}")
        print(f"    LLM + Lean: {lg:8} {show(lk, lf):14} ({input_check(raw, cabin, weight, size)})")
        print(f"    LLM alone:  {cg:8} {show(ck, cf)}")
    print(f"\n---- {model} totals")
    for name, label in (("lean", "LLM + Lean"), ("alone", "LLM alone ")):
        c = counts[name]
        print(f"  {label}: correct {c.get('correct', 0):2}   "
              f"safe {c.get('safe', 0):2}   WRONG {c.get('WRONG', 0):2}")

def ask(model, question):
    reply, _ = lean_answer(model, question, verbose=True)
    print(reply.get("statement", reply.get("reason", "")))

def main(argv):
    if len(argv) >= 2 and argv[0] == "ask":
        model = argv[1]
        if len(argv) > 2:
            ask(model, argv[2])
        else:
            while (q := input("> ").strip()):
                ask(model, q)
    elif argv and argv[0] == "bench":
        check_references()
        for m in (argv[1:] or ["llama3.2:3b"]):
            bench(m)
    elif argv and argv[0] == "check":
        check_references()
        check_points()
        check_prover()
    else:
        print(__doc__)

if __name__ == "__main__":
    main(sys.argv[1:])
