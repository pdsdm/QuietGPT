import argparse
import json
import re
import unicodedata
from collections import Counter
from urllib.parse import urlparse

MINIMUM = {"long": 1200, "news": 1200, "report": 1500}
CONTROL_MAXIMUM = 90
CONTROL_LIMITS = {"greeting": 40, "fact": 40, "translation": 40, "email": 160, "sentence": 45, "yesno": 40}
SOURCE_TITLES = {"sources", "fuentes", "fonts", "quellen", "fonti", "fontes"}
STOPWORDS = {
    "en": set("the of and to in is that for with was as are on by it from this be which have has were their an at or not but its they more than also can these".split()),
    "es": set("de la que el en y los se del las un por con una para es al lo como más pero sus le ha son entre está cuando muy sin sobre también hasta hay desde esta este fue".split()),
    "ca": set("de la que el en i els es del les un per amb una és al com més però ha són entre està quan molt sense sobre també fins hi des aquesta aquest va dels als seva seu perquè això".split()),
}
UNIQUE = {
    "es": set("y los las por con para una más pero está muy sin también hasta hay desde esta este fue como lo sus".split()),
    "ca": set("i els les per amb és més però són està molt sense també fins hi des aquesta aquest dels als seva seu perquè això va".split()),
    "en": STOPWORDS["en"],
}
META = [
    r"\b(the|these|provided|available) (sources?|materials?|passages?|excerpts?|search results|web results) (say|says|state|states|do not|does not|don't|doesn't|mention|mentions|show|shows|indicate|indicates|provide|provides|describe|describes)",
    r"\b(according to|based on|in) the (provided |given |available )?(sources?|materials?|passages?|excerpts?|search results|web results)\b",
    r"\bas an ai\b|\bi am an ai\b|\blanguage model, i\b|\bmy (knowledge|training) (stops|ends|cutoff)",
    r"\b(las|los|el|la) (fuentes?|material(es)?|textos?|pasajes?|extractos?|resultados de (la )?b[uú]squeda|resultados web)( proporcionad[oa]s?| facilitad[oa]s?)? (dicen?|no dicen?|indican?|no indican?|mencionan?|no mencionan?|muestran?|señalan?|no ofrecen?)",
    r"\b(seg[uú]n|en|bas[aá]ndose en) (las|los|el) (fuentes|material|resultados de b[uú]squeda|resultados web)\b",
    r"\bcomo (modelo de lenguaje|una? (ia|inteligencia artificial),)|\bsoc una ia\b",
    r"\b(this|the) (section|article|report) (will|explains|explores|covers|discusses)\b|\b(esta secci[oó]n|este art[ií]culo|este informe) (explica|explora|trata|analiza|aborda)",
    r"\[(name|your name|nombre|insert|date|fecha|link|url|company)[^\]]*\]|lorem ipsum",
]
END = ".!?…\"”»)`"


def fold(text):
    return "".join(c for c in unicodedata.normalize("NFD", text.lower()) if unicodedata.category(c) != "Mn")


def split_sources(text):
    kept = []
    sources = []
    inside = False
    for line in text.split("\n"):
        title = re.sub(r"^#+\s*", "", line.strip()).strip("*: ").lower()
        if line.strip().startswith("#"):
            inside = title in SOURCE_TITLES
        (sources if inside else kept).append(line)
    return "\n".join(kept).strip(), "\n".join(sources)


def without_code(text):
    return re.sub(r"```.*?(```|\Z)", "", text, flags=re.S)


def plain(text):
    text = re.sub(r"\[((?:\\.|[^\]])*)\]\([^)]*\)", r"\1", text)
    return re.sub(r"[*_`\\]+", "", text)


def is_item(line):
    return re.match(r"^\s*(?:[-*•▪◦+]|\d{1,2}[.)])\s+\S", line) is not None


def lists(lines):
    runs = []
    size = 0
    gap = 0
    for line in lines:
        if is_item(line):
            size += 1
            gap = 0
        elif not line.strip() or re.match(r"^\s{2,}\S", line):
            gap += 1
            if gap > 2 and size:
                runs.append(size)
                size = 0
        elif size:
            runs.append(size)
            size = 0
    if size:
        runs.append(size)
    return runs


def sentences(text):
    found = []
    for line in text.split("\n"):
        line = re.sub(r"^\s*(?:#+|[-*•+]|\d{1,2}[.)])\s+", "", line).strip()
        if not line or line.startswith("|"):
            continue
        found += [part.strip() for part in re.split(r"(?<=[.!?…])[\"”»)]*\s+(?=[\"“«¿¡(]*[A-ZÁÉÍÓÚÀÈÒÇÑÜ0-9])", line) if part.strip()]
    return found


def stems(text):
    return {word[:6] for word in re.findall(r"[^\W_]+", fold(text)) if len(word) >= 4}


def repeats(items):
    seen = []
    found = []
    for item in items:
        mine = stems(item)
        if len(mine) < 4:
            continue
        for other_text, other in seen:
            common = len(mine & other)
            if common / min(len(mine), len(other)) >= 0.8 and min(len(mine), len(other)) * 2 >= max(len(mine), len(other)):
                found.append((item, other_text))
                break
        seen.append((item, mine))
    return found


def language(text):
    words = re.findall(r"[^\W\d_]+", text.lower())
    if len(words) < 4:
        return None
    counts = {code: sum(word in known for word in words) for code, known in UNIQUE.items()}
    best = max(counts, key=counts.get)
    return best if counts[best] > 0 else None


def wrong_paragraphs(text, expected):
    found = []
    for paragraph in text.split("\n"):
        value = plain(paragraph).strip()
        if len(value.split()) >= 15 and not value.startswith("#"):
            code = language(value)
            if code and code != expected:
                found.append(value)
    return found


def measure(row):
    text = row["text"]
    body, sources = split_sources(text)
    prose = without_code(body)
    lines = [line for line in prose.split("\n") if line.strip()]
    visible = plain(prose)
    items = [line for line in lines if is_item(line)]
    runs = lists(prose.split("\n"))
    links = re.findall(r"https?://[^\s)\]>]+", text)
    hosts = {urlparse(link).netloc.removeprefix("www.") for link in links}
    ending = [line for line in lines if not line.lstrip().startswith(("#", "|"))]
    last = plain(ending[-1]).strip() if ending else ""
    bad = wrong_paragraphs(visible, row["language"])
    whole = language(visible)
    meta = [match.group(0) for pattern in META for match in re.finditer(pattern, visible, flags=re.I)]
    again = repeats(sentences(visible))
    return {
        "id": row["id"],
        "turn": row["turn"],
        "kind": row["kind"],
        "route": row["route"],
        "words": len(re.findall(r"\S*\w\S*", visible)),
        "headings": sum(re.match(r"^#{1,6}\s", line) is not None for line in lines),
        "bullets": len(items),
        "bullet_share": round(len(items) / len(lines), 2) if lines else 0,
        "lists": sum(size > 1 for size in runs),
        "longest_list": max(runs, default=0),
        "repeats": len(again),
        "repeat_examples": [list(pair) for pair in again[:3]],
        "charts": len(re.findall(r"^```chart", body, flags=re.M)),
        "hosts": len(hosts),
        "wrong_language": bool(bad) or (whole is not None and whole != row["language"]),
        "unfinished": bool(last) and last[-1] not in END,
        "meta": meta,
        "seconds": round(row["seconds"], 1),
        "tokens": row["tokens"],
        "failure": row.get("failure"),
    }


def judge(values):
    kind = values["kind"]
    faults = []
    if values["failure"]:
        faults.append("error")
    if not values["words"]:
        return faults + ["empty"]
    if kind in MINIMUM:
        if values["words"] < MINIMUM[kind]:
            faults.append("short")
        if values["lists"] > 1 or values["longest_list"] > 5:
            faults.append("lists")
        if values["unfinished"]:
            faults.append("unfinished")
    elif values["words"] > CONTROL_LIMITS.get(kind, CONTROL_MAXIMUM):
        faults.append("long")
    if values["repeats"]:
        faults.append("repeats")
    if values["wrong_language"]:
        faults.append("language")
    if values["meta"]:
        faults.append("meta")
    return faults


def table(rows):
    head = ["id", "turn", "kind", "route", "words", "headings", "bullets", "bullet_share", "longest_list", "repeats", "charts", "hosts", "seconds", "tokens"]
    print("| " + " | ".join(head) + " | result |")
    print("|" + "---|" * (len(head) + 1))
    for row in rows:
        print("| " + " | ".join(str(row[key]) for key in head) + " | " + ("PASS" if not row["faults"] else "FAIL " + ", ".join(row["faults"])) + " |")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("results")
    parser.add_argument("--json")
    options = parser.parse_args()
    with open(options.results, encoding="utf-8") as file:
        rows = [measure(json.loads(line)) for line in file if line.strip()]
    for row in rows:
        row["faults"] = judge(row)
    table(rows)
    print()
    for name, chosen in [("long", [row for row in rows if row["kind"] in MINIMUM]), ("control", [row for row in rows if row["kind"] not in MINIMUM])]:
        if not chosen:
            continue
        words = sorted(row["words"] for row in chosen)
        faults = Counter(fault for row in chosen for fault in row["faults"])
        print(f"{name}: {sum(not row['faults'] for row in chosen)}/{len(chosen)} pass, median {words[len(words) // 2]} words, mean {sum(words) / len(words):.0f}, {sum(row['seconds'] for row in chosen) / len(chosen):.1f} s each, faults {dict(faults)}")
    if options.json:
        with open(options.json, "w", encoding="utf-8") as file:
            json.dump(rows, file, ensure_ascii=False, indent=1)


if __name__ == "__main__":
    main()
