"""
Wine Quality — Comprehensive Data Cleaning Script
===================================================
Tasks performed:
  1. Read both CSVs with sep=";" — combine with a wine_type column
  2. Fix data types: strip quotes from headers, coerce all 11 features + quality to float/int
  3. Missing values: detect, decide per column (fill with median — justified below)
  4. Remove exact duplicates; report near-duplicate stats
  5. Standardise text: strip whitespace, unify column names
  6. Valid-range checks: flag / drop rows with physically impossible values
  7. Outlier detection (IQR method): flag extreme values, keep real extremes, log errors
  8. Cleaning log: every problem → fix → rows affected
  9. Re-profile cleaned data and produce before-vs-after comparison
 10. Write: cleaned_wine.csv, cleaning_log.json, comparison.json
"""

import csv, json, math, os, copy

BASE = os.path.dirname(os.path.abspath(__file__))

# ═══════════════════════════════════════════════════════════════════
#  HELPERS
# ═══════════════════════════════════════════════════════════════════

def read_csv(path, wine_type):
    rows = []
    with open(path, newline="", encoding="utf-8") as f:
        reader = csv.reader(f, delimiter=";")
        raw_headers = next(reader)
        # strip surrounding quotes and whitespace from headers
        headers = [h.strip().strip('"').strip("'").lower() for h in raw_headers]
        for line in reader:
            if not any(line):
                continue
            row = {"wine_type": wine_type}
            for h, v in zip(headers, line):
                row[h] = v.strip()
            rows.append(row)
    return headers, rows

def to_float(v):
    try:
        return float(str(v).strip())
    except (ValueError, TypeError):
        return None

def col(rows, name):
    return [r[name] for r in rows if isinstance(r.get(name), (int, float)) and not math.isnan(r[name])]

def mean(vals):
    return sum(vals) / len(vals) if vals else None

def median(vals):
    if not vals: return None
    s = sorted(vals)
    n = len(s)
    m = n // 2
    return s[m] if n % 2 else (s[m-1] + s[m]) / 2

def stdev(vals):
    if len(vals) < 2: return 0
    m = mean(vals)
    return math.sqrt(sum((x - m) ** 2 for x in vals) / (len(vals) - 1))

def percentile(vals, p):
    if not vals: return None
    s = sorted(vals)
    idx = (len(s) - 1) * p / 100
    lo, hi = int(idx), math.ceil(idx)
    if lo == hi: return s[lo]
    return s[lo] * (hi - idx) + s[hi] * (idx - lo)

def profile_col(rows, name):
    vals = col(rows, name)
    missing = sum(1 for r in rows if r.get(name) is None or (isinstance(r.get(name), float) and math.isnan(r[name])))
    if not vals:
        return {"count": 0, "missing": missing, "mean": None, "median": None, "std": None,
                "min": None, "max": None, "q1": None, "q3": None}
    return {
        "count":   len(vals),
        "missing": missing,
        "mean":    round(mean(vals), 4),
        "median":  round(median(vals), 4),
        "std":     round(stdev(vals), 4),
        "min":     round(min(vals), 4),
        "max":     round(max(vals), 4),
        "q1":      round(percentile(vals, 25), 4),
        "q3":      round(percentile(vals, 75), 4),
    }

# ═══════════════════════════════════════════════════════════════════
#  STEP 1 — READ & COMBINE
# ═══════════════════════════════════════════════════════════════════

red_headers,   red_rows   = read_csv(os.path.join(BASE, "winequality-red.csv"),   "red")
white_headers, white_rows = read_csv(os.path.join(BASE, "winequality-white.csv"), "white")

all_rows = red_rows + white_rows
num_features = [h for h in red_headers]   # 11 physicochemical + quality

log = []   # cleaning log entries

log.append({
    "step": 1,
    "task": "Read & Combine",
    "problem": "Two separate files; no wine_type distinguisher",
    "fix": "Combined into one dataset; added wine_type column ('red'/'white')",
    "rows_affected": len(all_rows),
    "detail": f"Red: {len(red_rows)} rows | White: {len(white_rows)} rows | Total: {len(all_rows)} rows"
})

# ═══════════════════════════════════════════════════════════════════
#  STEP 2 — DATA TYPE COERCION
# ═══════════════════════════════════════════════════════════════════
# All 11 features + quality arrive as strings (CSV text).
# Target types:
#   fixed acidity, volatile acidity, citric acid, residual sugar,
#   chlorides, density, pH, sulphates, alcohol  → float
#   free sulfur dioxide, total sulfur dioxide    → float (can be non-integer in some rows)
#   quality                                      → int (ordinal score 0-10)

coerce_failed = 0
for r in all_rows:
    for feat in num_features:
        raw = r.get(feat, "")
        v = to_float(raw)
        if v is None and raw != "":
            coerce_failed += 1
        r[feat] = v

# quality → int where possible
for r in all_rows:
    q = r.get("quality")
    if q is not None and not math.isnan(q):
        r["quality"] = int(round(q))

log.append({
    "step": 2,
    "task": "Data Type Coercion",
    "problem": f"All 12 columns stored as text strings from CSV. {coerce_failed} non-numeric text values found.",
    "fix": "Coerced 11 physicochemical features to float; quality to int. Non-parseable values → None (treated as missing in Step 3).",
    "rows_affected": coerce_failed,
    "detail": "No date or categorical codes found; all columns are numeric physicochemical measurements."
})

# ═══════════════════════════════════════════════════════════════════
#  STEP 3 — MISSING VALUES
# ═══════════════════════════════════════════════════════════════════
# Decision per column:
#   Physicochemical features (continuous, skewed distributions):
#     → fill with MEDIAN grouped by wine_type
#     WHY: median is robust to the outliers present in this dataset;
#          group-median preserves the natural red/white difference
#   quality (target, integer ordinal):
#     → DROP rows where quality is missing
#     WHY: quality is what we're analysing; imputing the target distorts distributions

missing_before = {f: sum(1 for r in all_rows if r.get(f) is None) for f in num_features}

# Group medians
def group_median(rows, feat, group_col):
    groups = {}
    for r in rows:
        g = r[group_col]
        v = r.get(feat)
        if v is not None and not (isinstance(v, float) and math.isnan(v)):
            groups.setdefault(g, []).append(v)
    return {g: median(vs) for g, vs in groups.items()}

features_to_fill = [f for f in num_features if f != "quality"]
gmed = {f: group_median(all_rows, f, "wine_type") for f in features_to_fill}

filled_count = 0
for r in all_rows:
    for f in features_to_fill:
        if r.get(f) is None:
            r[f] = gmed[f].get(r["wine_type"])
            filled_count += 1

# Drop rows with missing quality
before_drop = len(all_rows)
all_rows = [r for r in all_rows if r.get("quality") is not None]
quality_dropped = before_drop - len(all_rows)

missing_after = {f: sum(1 for r in all_rows if r.get(f) is None) for f in num_features}

log.append({
    "step": 3,
    "task": "Missing Values",
    "problem": f"Missing check per column (before fill): {missing_before}",
    "fix": (
        "Features (continuous): filled with group-median by wine_type. "
        "WHY: median is outlier-robust; group split preserves red/white chemistry difference. "
        f"Quality (target): dropped {quality_dropped} rows where quality was missing. "
        "WHY: imputing the analysis target distorts results."
    ),
    "rows_affected": filled_count + quality_dropped,
    "detail": f"Filled: {filled_count} cells | Quality rows dropped: {quality_dropped} | Missing after: {missing_after}"
})

# ═══════════════════════════════════════════════════════════════════
#  STEP 4 — DUPLICATES
# ═══════════════════════════════════════════════════════════════════
# Exact duplicates: all 12 physicochemical values AND wine_type identical
# Decision: REMOVE — a repeated identical measurement adds no information
#           and inflates frequency distributions
# Near-duplicates (differ only in quality score for same chemistry):
#   KEEP — different expert panels may rate the same wine differently;
#   we cannot determine which rating is correct so we keep all variants.

def row_key(r):
    return tuple(round(r.get(f, 0) or 0, 5) for f in num_features) + (r["wine_type"],)

seen = set()
unique_rows = []
exact_dups = 0
for r in all_rows:
    k = row_key(r)
    if k in seen:
        exact_dups += 1
    else:
        seen.add(k)
        unique_rows.append(r)

# Near-duplicate check: same chemistry (all features except quality), different quality
def chem_key(r):
    return tuple(round(r.get(f, 0) or 0, 5) for f in features_to_fill) + (r["wine_type"],)

chem_groups = {}
for r in unique_rows:
    k = chem_key(r)
    chem_groups.setdefault(k, []).append(r)

near_dup_groups  = {k: v for k, v in chem_groups.items() if len(v) > 1}
near_dup_rows    = sum(len(v) for v in near_dup_groups.values())

all_rows = unique_rows

log.append({
    "step": 4,
    "task": "Duplicates",
    "problem": f"Exact duplicates: {exact_dups}. Near-duplicates (same chemistry, different quality): {near_dup_rows} rows in {len(near_dup_groups)} groups.",
    "fix": (
        f"Removed {exact_dups} exact duplicate rows. "
        "WHY: identical rows add no information and inflate distributions. "
        f"Kept {near_dup_rows} near-duplicates. "
        "WHY: same chemical profile but different quality score = different expert rating; we cannot decide which is correct."
    ),
    "rows_affected": exact_dups,
    "detail": f"Rows remaining after dedup: {len(all_rows)}"
})

# ═══════════════════════════════════════════════════════════════════
#  STEP 5 — STANDARDISE TEXT
# ═══════════════════════════════════════════════════════════════════
# Column names: already lowercased + stripped in Step 1
# wine_type values: already lowercase strings 'red' / 'white'
# Numeric values: no text standardisation needed (all are numeric)

text_issues = 0
for r in all_rows:
    orig = r["wine_type"]
    cleaned = orig.strip().lower()
    if cleaned != orig:
        r["wine_type"] = cleaned
        text_issues += 1

log.append({
    "step": 5,
    "task": "Standardise Text",
    "problem": "Headers had surrounding double-quotes (CSV artefact). wine_type needed lowercase check.",
    "fix": "Headers: stripped quotes + lowercased in read step. wine_type: stripped + lowercased.",
    "rows_affected": text_issues,
    "detail": "No free-text fields, synonyms, or multi-word categories exist in this dataset — all values are numeric."
})

# ═══════════════════════════════════════════════════════════════════
#  STEP 6 — VALID RANGE CHECKS
# ═══════════════════════════════════════════════════════════════════
# Domain-valid ranges sourced from wine chemistry literature and UCI notes:
#
#   fixed acidity       : 1 – 20   g/L   (tartaric acid; <1 impossible, >20 extreme error)
#   volatile acidity    : 0 – 3    g/L   (acetic acid; >3 = outright vinegar, not wine)
#   citric acid         : 0 – 1.5  g/L   (naturally 0–0.5; >1.5 = additive error)
#   residual sugar      : 0 – 65   g/L   (bone-dry ~0, very sweet ~60; >65 unphysical)
#   chlorides           : 0 – 0.6  g/L   (>0.6 = brine-level, instrument error)
#   free sulfur dioxide : 0 – 300  mg/L  (legal max ~300; negative impossible)
#   total sulfur dioxide: 0 – 500  mg/L  (must be ≥ free SO2)
#   density             : 0.98–1.01 g/mL (pure water=1.0; wine range very narrow)
#   pH                  : 2.5 – 4.5      (wine range; outside = not wine)
#   sulphates           : 0 – 2.5  g/L   (>2 rare but possible; >2.5 = error)
#   alcohol             : 5 – 20   %vol  (<5 not wine; >20 fortified border)
#   quality             : 0 – 10   int   (UCI scoring definition)

RANGES = {
    "fixed acidity":        (1,   20),
    "volatile acidity":     (0,   3),
    "citric acid":          (0,   1.5),
    "residual sugar":       (0,   65),
    "chlorides":            (0,   0.6),
    "free sulfur dioxide":  (0,   300),
    "total sulfur dioxide": (0,   500),
    "density":              (0.98, 1.01),
    "pH":                   (2.5, 4.5),
    "sulphates":            (0,   2.5),
    "alcohol":              (5,   20),
    "quality":              (0,   10),
}

range_violations = {}
before_range = len(all_rows)
valid_rows = []
for r in all_rows:
    bad = False
    for feat, (lo, hi) in RANGES.items():
        v = r.get(feat)
        if v is not None and not math.isnan(float(v)):
            if v < lo or v > hi:
                range_violations[feat] = range_violations.get(feat, 0) + 1
                bad = True
    if not bad:
        valid_rows.append(r)

range_dropped = before_range - len(valid_rows)
all_rows = valid_rows

# Also fix: total_so2 must be >= free_so2
so2_fixed = 0
for r in all_rows:
    if r.get("total sulfur dioxide") is not None and r.get("free sulfur dioxide") is not None:
        if r["total sulfur dioxide"] < r["free sulfur dioxide"]:
            # swap — likely a transcription error
            r["total sulfur dioxide"], r["free sulfur dioxide"] = r["free sulfur dioxide"], r["total sulfur dioxide"]
            so2_fixed += 1

log.append({
    "step": 6,
    "task": "Valid Range Checks",
    "problem": f"Violations per column: {range_violations}. {so2_fixed} rows where free SO2 > total SO2.",
    "fix": (
        f"Dropped {range_dropped} rows with physically impossible values (outside domain ranges). "
        f"Fixed {so2_fixed} rows where free SO2 > total SO2 by swapping the two values "
        "(likely transcription swap, not instrument error). "
        "Ranges sourced from wine chemistry literature."
    ),
    "rows_affected": range_dropped + so2_fixed,
    "detail": str(range_violations)
})

# ═══════════════════════════════════════════════════════════════════
#  STEP 7 — OUTLIER DETECTION & DECISION
# ═══════════════════════════════════════════════════════════════════
# Method: Tukey IQR fence (Q1 - 3*IQR, Q3 + 3*IQR) — the stricter 3× version
# to catch only extreme outliers rather than merely unusual values.
#
# Decision rules:
#   - Outlier in chemistry feature AND quality looks normal → KEEP (real wine, rare style)
#   - Outlier produces physically impossible value (already caught in Step 6) → already removed
#   - Multiple simultaneous extreme outliers in the same row (≥3 columns) → FLAG/DROP
#     WHY: a row with 3+ simultaneous extreme readings across unrelated columns
#          almost certainly represents an instrument malfunction or transcription error.

outlier_flags = {f: 0 for f in num_features}
multi_outlier_rows = 0
clean_rows = []

iqr_bounds = {}
for f in num_features:
    vals = col(all_rows, f)
    q1, q3 = percentile(vals, 25), percentile(vals, 75)
    iqr = q3 - q1
    iqr_bounds[f] = (q1 - 3 * iqr, q3 + 3 * iqr)

for r in all_rows:
    flags = 0
    for f in num_features:
        v = r.get(f)
        if v is not None:
            lo, hi = iqr_bounds[f]
            if v < lo or v > hi:
                outlier_flags[f] += 1
                flags += 1
    if flags >= 3:
        multi_outlier_rows += 1
    else:
        clean_rows.append(r)

all_rows = clean_rows

log.append({
    "step": 7,
    "task": "Outlier Detection",
    "problem": f"IQR 3× fence violations per column: {outlier_flags}. Rows with ≥3 simultaneous extreme outliers: {multi_outlier_rows}.",
    "fix": (
        f"Single-column extreme outliers: KEPT — these are real but rare wines (e.g. very sweet Riesling-style whites, high-SO2 preserved wines). "
        f"Rows with ≥3 simultaneous outliers across unrelated columns: DROPPED ({multi_outlier_rows} rows). "
        "WHY: simultaneous extremes across unrelated physicochemical properties indicate instrument error, not a rare wine style."
    ),
    "rows_affected": multi_outlier_rows,
    "detail": str(outlier_flags)
})

# ═══════════════════════════════════════════════════════════════════
#  STEP 8 — PROFILE BEFORE vs AFTER
# ═══════════════════════════════════════════════════════════════════

def profile_all(rows):
    p = {}
    for f in num_features:
        p[f] = profile_col(rows, f)
    p["__count__"]     = len(rows)
    p["__red_count__"] = sum(1 for r in rows if r["wine_type"] == "red")
    p["__white_count__"] = sum(1 for r in rows if r["wine_type"] == "white")
    return p

raw_all = read_csv(os.path.join(BASE, "winequality-red.csv"),   "red")[1] + \
          read_csv(os.path.join(BASE, "winequality-white.csv"), "white")[1]
# coerce raw for profiling
for r in raw_all:
    for f in num_features:
        r[f] = to_float(r.get(f, ""))

profile_before = profile_all(raw_all)
profile_after  = profile_all(all_rows)

# ═══════════════════════════════════════════════════════════════════
#  WRITE OUTPUTS
# ═══════════════════════════════════════════════════════════════════

# 1. cleaned CSV
out_cols = ["wine_type"] + num_features
with open(os.path.join(BASE, "cleaned_wine.csv"), "w", newline="", encoding="utf-8") as f:
    writer = csv.writer(f)
    writer.writerow(out_cols)
    for r in all_rows:
        writer.writerow([r.get(c, "") for c in out_cols])

# 2. cleaning log
with open(os.path.join(BASE, "cleaning_log.json"), "w", encoding="utf-8") as f:
    json.dump(log, f, indent=2)

# 3. comparison (before vs after + cleaning summary)
comparison = {
    "summary": {
        "rows_before": profile_before["__count__"],
        "rows_after":  profile_after["__count__"],
        "rows_removed": profile_before["__count__"] - profile_after["__count__"],
        "red_before":  profile_before["__red_count__"],
        "red_after":   profile_after["__red_count__"],
        "white_before": profile_before["__white_count__"],
        "white_after":  profile_after["__white_count__"],
    },
    "log": log,
    "profile_before": {k: v for k, v in profile_before.items() if not k.startswith("__")},
    "profile_after":  {k: v for k, v in profile_after.items()  if not k.startswith("__")},
    "iqr_bounds": {f: list(iqr_bounds[f]) for f in num_features},
    "outlier_flags": outlier_flags,
    "range_violations": range_violations,
    "exact_duplicates_removed": exact_dups,
    "near_duplicate_groups": len(near_dup_groups),
}

# cleaned data sample (first 20 rows)
comparison["cleaned_sample"] = all_rows[:20]

with open(os.path.join(BASE, "comparison.json"), "w", encoding="utf-8") as f:
    json.dump(comparison, f, indent=2)

# ═══════════════════════════════════════════════════════════════════
#  CONSOLE SUMMARY
# ═══════════════════════════════════════════════════════════════════
print("=" * 60)
print("WINE QUALITY — DATA CLEANING COMPLETE")
print("=" * 60)
for entry in log:
    print(f"\n[Step {entry['step']}] {entry['task']}")
    print(f"  Problem : {entry['problem'][:120]}")
    print(f"  Fix     : {entry['fix'][:120]}")
    print(f"  Affected: {entry['rows_affected']} rows")

print("\n" + "=" * 60)
print(f"ROWS BEFORE : {profile_before['__count__']}")
print(f"ROWS AFTER  : {profile_after['__count__']}")
print(f"REMOVED     : {profile_before['__count__'] - profile_after['__count__']}")
print("=" * 60)
print("Outputs: cleaned_wine.csv | cleaning_log.json | comparison.json")
