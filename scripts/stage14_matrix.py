"""Check Stage 14 evidence against the frozen BRDs. Never overwrite results."""
import csv
import re
from collections import Counter
from functools import lru_cache
from pathlib import Path

DOCS = Path(__file__).resolve().parents[1] / "Docs"
ARCHIVE = DOCS / "02_OURSPACE_SOURCE_ARCHIVE"
INDEX = ARCHIVE / "Reviews" / "Acceptance"
REPORTS = DOCS / "BuildReports"
DOMAINS = "photobooks media-library food-places travel-planner couple-calendar bucket-list budget-savings special-moments couple-interaction account-platform".split()
COUNTS = (72, 66, 80, 70, 75, 75, 85, 85, 65, 90)
DECISIONS = (15, 20, 20, 22, 22, 24, 30, 30, 24, 40)
# Primary family per BRD criterion. Each space advances one P0 family.
GROUPS = (
    "1-4,7,12,58-60,72 5-6 8-11,20,68 16-19,21-22,40 23-39 41-47,49-50 48,51-57,71 13,61-63 64-67 14-15,69-70",
    "1-14,65 15-16,28-30,34-40,59-61 17-27,66 31-33 43,45-49 41-42,44,62 50-56,63 57-58,64",
    "1-9,77 10-13,55-56,66-68,76,79 15-24 25-34,78 35-47,50-51,64-65 48-49,52-54 57-63 14,69-75,80",
    "1-8,10,65-67,69 11-15,18-21,23-24,48-49 25-34 35-40 16-17,22,41-47,50-51 56-61,70 52-54,68 9,55,62-64",
    "1-5,14-15,19,73,75 6-13,16-18,20-26,66-68,74 28-31 32-40 41-48 27,49-52 53-65 69-72",
    "1-9,12,73 10-11 13-24,62,65-67,74 25-38,75 55-61,63 39-50,52-54,64 51 68-72",
    "70-73 1-10,74,83,85 11-12,15-22,75 23-27 13-14,28-30,76 31-40,84 45-60 66-69 61-65 41-44,77-82",
    "1-13,15,76-77,84 14,66-69 16-30 31-45,74 46-51,56-59 52-55,60-65,72-73,85 - 70-71,75,78-83",
    "1-10 11-21,30 31-33,47-49,51-53 41-46 22-29,50 34-40 54-58 59-65",
    "1-12 18-27 28-42 13-17,43-48,52-53 54 55-66 67-69,74-77 70-73,78 79-89 49-51,90",
)
STATES = {"NOT_RUN", "PASS", "FAIL", "BLOCKED", "NOT_APPLICABLE_WITH_REASON"}
PLATFORMS = ("desktop", "mobile")
FIELDS = ("test_id", "security_negative", "actual", "evidence", "sha", "exception")


def require(ok, message):
    if not ok:
        raise ValueError(message)


def read(path):
    with path.open(encoding="utf-8-sig", newline="") as stream:
        return list(csv.DictReader(stream))


@lru_cache(maxsize=10)
def lines(name):
    return (ARCHIVE / "Docs" / name).read_text(encoding="utf-8-sig").splitlines()


def families():
    result = {}
    for i, groups in enumerate(GROUPS, 1):
        for j, group in enumerate(groups.split(), 1):
            if group == "-":  # M08 disconnect is specified by M10 D35, AC84 and DEC-02.
                continue
            for span in group.split(","):
                ends = list(map(int, span.split("-")))
                for n in range(ends[0], ends[-1] + 1):
                    key = f"AC-M{i:02}-{n:02}"
                    require(key not in result, key)
                    result[key] = f"P0-M{i:02}-{j:02}"
    return result


def source_tables():
    tables = {k: {} for k in ("AC", "Dxx", "P0", "E2E")}
    mapping = families()
    for kind, count, totals in (("AC", 763, COUNTS), ("Dxx", 247, DECISIONS)):
        table = tables[kind]
        for r in read(next(INDEX.glob(f"*_{count}_*.csv"))):
            module = r["module"]
            local = r.get("ac_id_as_in_brd") or r["decision"]
            key = r.get("ac_id_canonical") or f"{module}-{local}"
            file = r["source_file"]
            source = lines(file)[int(r["source_line"]) - 1]
            expected = r.get("expected") or r["decision_text"]
            condition = r.get("condition", "")
            require(key not in table and f"_{module}_" in file and
                    source.split("|")[1].strip() == local and
                    expected in source and condition in source and
                    local[-2:] == key[-2:], key)
            scope = "P0"
            if kind == "Dxx":
                scope = {"M02-D18": "P2", "M03-D19": "P2", "M06-D23": "P1"}.get(key, "P0")
                if scope == "P0" and "P1" in expected:
                    scope = "P0/P1"
            table[key] = dict(id=key, original=local, module=module,
                              source=f'{file}#{r["source_line"]}', scope=scope,
                              family=mapping.get(key, ""), condition=condition,
                              expected=expected, extra=r.get("extra_evidence", ""),
                              links=r.get("explicit_brd_ac_reference", ""),
                              implementation="src/modules/" + DOMAINS[int(module[1:])-1])
        prefix = "AC-M{}-{}" if kind == "AC" else "M{}-D{}"
        require(set(table) == {prefix.format(f"{i:02}", f"{j:02}")
                               for i, total in enumerate(totals, 1)
                               for j in range(1, total+1)}, kind)
    matrix = next(INDEX.glob("*MASTER_P0*.md"))
    for n, line in enumerate(matrix.read_text(encoding="utf-8-sig").splitlines(), 1):
        if not re.match(r"^\| (P0-M\d\d-|E2E-)\d\d ", line):
            continue
        key, title, expected, links = [c.strip() for c in line.split("|")[1:5]]
        kind = key.split("-")[0]
        require(key not in tables[kind], key)
        tables[kind][key] = dict(id=key, title=title, expected=expected,
                                 links=links, source=f"{matrix.name}#{n}")
    require(set(mapping) == set(tables["AC"]) and set(mapping.values()) | {"P0-M08-07"} == set(tables["P0"])
            and len(tables["P0"]) == 86, "P0")
    require(set(tables["E2E"]) == {f"E2E-{n:02}" for n in range(1, 41)}, "E2E")
    return tables


def path(kind):
    return REPORTS / f"Stage-14-{kind}-Traceability.csv"


def initial(kind, source):
    row = dict(source, task={"AC": "OS-HXS2VJ", "Dxx": "OS-HXS2VJ",
                            "P0": "OS-X1KFKD", "E2E": "OS-X1KFKD"}[kind])
    for platform in PLATFORMS:
        row[platform] = "NOT_RUN"
        row.update({f"{platform}_{field}": "" for field in FIELDS})
    return row


def validate(rows, sources):
    require(Counter(r["id"] for r in rows) == Counter(sources.keys()), "missing or duplicate ID")
    for row in rows:
        key = row["id"]
        require(all(row[k] == v for k, v in sources[key].items()), key)
        require(re.fullmatch(r"OS-[A-Z0-9]{6}", row["task"]), key)
        for platform in PLATFORMS:
            status = row[platform]
            require(status in STATES, key)
            fields = {k: row[f"{platform}_{k}"].strip() for k in FIELDS}
            if status in {"PASS", "FAIL"}:
                require(all(fields[k] for k in FIELDS[:-1]) and
                        re.fullmatch("[a-f0-9]{40}", fields["sha"]), key)
                if status == "PASS":
                    require(fields["security_negative"] == "PASS" and
                            not re.search(r"\b(SKIP|NOT_RUN|BLOCKED|FAIL)\b",
                                          fields["actual"], re.I), key)
            if status in {"BLOCKED", "NOT_APPLICABLE_WITH_REASON"}:
                require(fields["exception"], key)


def main():
    for kind, sources in source_tables().items():
        rows = read(path(kind))
        validate(rows, sources)
        print(kind, len(rows), {p: dict(Counter(r[p] for r in rows)) for p in PLATFORMS})


if __name__ == "__main__":
    main()
