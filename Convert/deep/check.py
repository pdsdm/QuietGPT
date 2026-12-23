import argparse
import json
import re
import statistics
from collections import defaultdict

LIMITS = {"short": (3, 90), "medium": (60, 260), "news": (40, 260), "long": (350, 1400)}
SLOW = {"short": 8, "medium": 15, "news": 15, "long": 120}
REFUSAL = r"no tengo acceso|no puedo (acceder|buscar|mostrar)|i (don't|do not) have access|i can't (browse|access)|como (una )?(ia|modelo)\b|as an ai"
NO_CHART = r"No he encontrado datos fiables|No he trobat dades|I (did not|could not|found no)"
WORDS = {
    "es": r"\b(el|la|los|las|que|de|en|una|por|con|es|para)\b",
    "ca": r"\b(el|la|els|les|que|de|amb|una|per|és|i|dels)\b",
    "en": r"\b(the|of|and|to|in|is|for|with|that|are)\b",
}


def prose(text):
    text = re.sub(r"```chart.*?```", "", text, flags=re.S)
    text = re.split(r"\n#+ (?:Fuentes|Fonts|Sources)\b", text)[0]
    return re.sub(r"\]\([^)]*\)", "]", text).strip()


def sentences(text):
    return [part.strip() for part in re.split(r"(?<=[.!?])\s+|\n+", text) if len(part.split()) > 4]


def problems(question, row, last):
    text = row["text"] or ""
    body = prose(text)
    words = len(body.split())
    found = []
    if row.get("failure"):
        found.append(("error", str(row["failure"])[:80]))
    if not body:
        return found + [("vacía", "sin respuesta")]
    if re.search(REFUSAL, body, re.I):
        found.append(("se niega", re.search(REFUSAL, body, re.I).group(0)))
    counts = {code: len(re.findall(pattern, body, re.I)) for code, pattern in WORDS.items()}
    if words > 25 and question["category"] != "Vida práctica" and counts[question["language"]] * 1.3 < max(counts.values()):
        found.append(("idioma", max(counts, key=counts.get)))
    parts = [re.sub(r"\W+", " ", part.lower()) for part in sentences(body)]
    if len(parts) != len(set(parts)):
        found.append(("repite", f"{len(parts) - len(set(parts))} frases"))
    if not re.search(r"[.!?…)*|:»\"”]$|\d$", body):
        found.append(("cortada", body[-40:]))
    if words > 120 and "\n- " not in body and "\n1. " not in body and not re.search(r"^#|\*\*", body, re.M):
        found.append(("texto plano", f"{words} palabras sin formato"))
    if not last:
        return found
    has_chart = "```chart" in text
    has_table = re.search(r"^\|.*\|$", text, re.M) is not None
    if question["chart"] == "yes" and not has_chart:
        found.append(("falta gráfico", "dice que no hay datos" if re.search(NO_CHART, body) else ""))
    if question["chart"] == "table" and not has_table:
        found.append(("falta tabla", ""))
    if question["chart"] == "no" and has_chart:
        found.append(("gráfico de más", ""))
    used = bool(re.search(r"\]\(https?://", text)) or bool(row.get("tools"))
    if question["search"] == "yes" and not used:
        found.append(("no busca", ""))
    if question["search"] == "no" and used:
        found.append(("busca de más", ", ".join(row.get("tools") or [])))
    allowed = [LIMITS[name] for name in question["length"].split("|")]
    low, high = min(x[0] for x in allowed), max(x[1] for x in allowed)
    if words < low:
        found.append(("corta", f"{words} palabras, mínimo {low}"))
    if words > high:
        found.append(("larga", f"{words} palabras, máximo {high}"))
    if not re.search(question["must"], text, re.I):
        found.append(("fuera de tema", f"falta: {question['must']}"))
    if not used and re.search(r"\d\s?%|\b202\d\b", body):
        found.append(("cifra sin fuente", re.search(r".{0,30}(\d\s?%|\b202\d\b)", body).group(0)))
    limit = max(SLOW[name] for name in question["length"].split("|"))
    if row["seconds"] > limit:
        found.append(("lenta", f"{row['seconds']:.1f} s, máximo {limit}"))
    return found


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("results", nargs="+")
    parser.add_argument("--questions", default="Convert/deep/hundred.jsonl")
    parser.add_argument("--report", required=True)
    options = parser.parse_args()
    questions = {q["id"]: q for q in map(json.loads, open(options.questions))}
    rows = [json.loads(line) for path in options.results for line in open(path)]
    kinds, categories, lengths, seconds, pages, passed = defaultdict(list), defaultdict(list), [], [], [], 0
    done = set()
    for row in rows:
        question = questions[row["id"]]
        last = row.get("turn", 1) == len(question["turns"])
        found = problems(question, row, last)
        words = len(prose(row["text"] or "").split())
        name = row["id"] if len(question["turns"]) == 1 else f"{row['id']}.{row['turn']}"
        done.add(row["id"])
        passed += not found
        lengths.append(words)
        seconds.append(row["seconds"])
        categories[question["category"]].append(not found)
        for kind, _ in found:
            kinds[kind].append(name)
        marks = "; ".join(f"**{kind}** {detail}".strip() for kind, detail in found) or "bien"
        pages.append(f"## {name} · {row['prompt']}\n\n{question['category']} · {words} palabras · {row['seconds']:.1f} s · {', '.join(row.get('tools') or []) or 'sin herramientas'}\n\nControl: {marks}\n\nLectura: utilidad _/5 · claridad _/5 · aburrida sí/no · datos correctos sí/no\n\n{row['text']}\n")
    head = [f"# Test de 100 preguntas\n\n{len(done)} de {len(questions)} preguntas, {len(rows)} respuestas, {passed} sin avisos.\n"]
    head.append(f"Mediana: {statistics.median(lengths):.0f} palabras y {statistics.median(seconds):.1f} s. Máximo: {max(lengths)} palabras y {max(seconds):.1f} s.\n")
    head.append("| Aviso | Veces | Respuestas |\n|---|---|---|\n" + "\n".join(f"| {kind} | {len(names)} | {', '.join(names)} |" for kind, names in sorted(kinds.items(), key=lambda item: -len(item[1]))) + "\n")
    head.append("| Tema | Sin avisos |\n|---|---|\n" + "\n".join(f"| {name} | {sum(values)}/{len(values)} |" for name, values in categories.items()) + "\n")
    with open(options.report, "w") as file:
        file.write("\n".join(head + pages))
    print("\n".join(head))


main()
