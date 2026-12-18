"""
Wine Quality Data Analysis
Reads, cleans, computes statistics, and exports results to results.json
for the HTML dashboard.
"""

import json
import math
import csv
import os

# ── helpers ──────────────────────────────────────────────────────────────────

def read_csv(path):
    rows = []
    with open(path, newline="", encoding="utf-8") as f:
        reader = csv.DictReader(f, delimiter=";")
        for row in reader:
            rows.append({k: float(v) for k, v in row.items()})
    return rows

def col(rows, name):
    return [r[name] for r in rows]

def mean(values):
    return sum(values) / len(values)

def median(values):
    s = sorted(values)
    n = len(s)
    mid = n // 2
    return s[mid] if n % 2 else (s[mid - 1] + s[mid]) / 2

def stdev(values):
    m = mean(values)
    return math.sqrt(sum((x - m) ** 2 for x in values) / (len(values) - 1))

def minv(values): return min(values)
def maxv(values): return max(values)

def percentile(values, p):
    s = sorted(values)
    idx = (len(s) - 1) * p / 100
    lo, hi = int(idx), math.ceil(idx)
    if lo == hi:
        return s[lo]
    return s[lo] * (hi - idx) + s[hi] * (idx - lo)

def freq(values):
    d = {}
    for v in values:
        k = int(v)
        d[k] = d.get(k, 0) + 1
    return dict(sorted(d.items()))

def histogram(values, bins=10):
    lo, hi = min(values), max(values)
    width = (hi - lo) / bins
    counts = [0] * bins
    labels = []
    for i in range(bins):
        labels.append(round(lo + i * width, 3))
    for v in values:
        idx = min(int((v - lo) / width), bins - 1)
        counts[idx] += 1
    return labels, counts

def correlation(x, y):
    mx, my = mean(x), mean(y)
    num = sum((xi - mx) * (yi - my) for xi, yi in zip(x, y))
    den = math.sqrt(sum((xi - mx) ** 2 for xi in x) * sum((yi - my) ** 2 for yi in y))
    return round(num / den, 4) if den else 0

def missing_count(rows, col_name):
    return sum(1 for r in rows if r.get(col_name) is None or math.isnan(r[col_name]))

# ── load data ─────────────────────────────────────────────────────────────────

base = os.path.dirname(os.path.abspath(__file__))
red_rows   = read_csv(os.path.join(base, "winequality-red.csv"))
white_rows = read_csv(os.path.join(base, "winequality-white.csv"))

columns = list(red_rows[0].keys())
numeric_cols = [c for c in columns if c != "quality"]

# ── dataset overview ──────────────────────────────────────────────────────────

overview = {
    "red_count":   len(red_rows),
    "white_count": len(white_rows),
    "total":       len(red_rows) + len(white_rows),
    "features":    len(columns) - 1,
    "target":      "quality",
    "missing_red":   {c: missing_count(red_rows,   c) for c in columns},
    "missing_white": {c: missing_count(white_rows, c) for c in columns},
}

# ── descriptive statistics ─────────────────────────────────────────────────────

def describe(rows, label):
    stats = {}
    for c in columns:
        vals = col(rows, c)
        stats[c] = {
            "mean":   round(mean(vals), 4),
            "median": round(median(vals), 4),
            "std":    round(stdev(vals), 4),
            "min":    round(minv(vals), 4),
            "max":    round(maxv(vals), 4),
            "q1":     round(percentile(vals, 25), 4),
            "q3":     round(percentile(vals, 75), 4),
        }
    return stats

red_stats   = describe(red_rows,   "Red")
white_stats = describe(white_rows, "White")

# ── quality distribution ───────────────────────────────────────────────────────

red_quality_dist   = freq(col(red_rows,   "quality"))
white_quality_dist = freq(col(white_rows, "quality"))

# ── correlation with quality ───────────────────────────────────────────────────

def corr_with_quality(rows):
    q = col(rows, "quality")
    return {c: correlation(col(rows, c), q) for c in numeric_cols}

red_corr   = corr_with_quality(red_rows)
white_corr = corr_with_quality(white_rows)

# ── alcohol vs quality (avg alcohol per quality score) ───────────────────────

def avg_by_quality(rows, feature):
    groups = {}
    for r in rows:
        k = int(r["quality"])
        groups.setdefault(k, []).append(r[feature])
    return {k: round(mean(v), 4) for k, v in sorted(groups.items())}

red_alc_vs_q   = avg_by_quality(red_rows,   "alcohol")
white_alc_vs_q = avg_by_quality(white_rows, "alcohol")

# ── volatile acidity vs quality ───────────────────────────────────────────────

red_va_vs_q   = avg_by_quality(red_rows,   "volatile acidity")
white_va_vs_q = avg_by_quality(white_rows, "volatile acidity")

# ── sulphates vs quality ──────────────────────────────────────────────────────

red_sulph_vs_q   = avg_by_quality(red_rows,   "sulphates")
white_sulph_vs_q = avg_by_quality(white_rows, "sulphates")

# ── boxplot data for alcohol by quality ───────────────────────────────────────

def boxplot_by_quality(rows, feature):
    groups = {}
    for r in rows:
        k = int(r["quality"])
        groups.setdefault(k, []).append(r[feature])
    result = {}
    for k, vals in sorted(groups.items()):
        q1  = percentile(vals, 25)
        q3  = percentile(vals, 75)
        iqr = q3 - q1
        result[k] = {
            "min":    round(max(min(vals), q1 - 1.5 * iqr), 4),
            "q1":     round(q1, 4),
            "median": round(median(vals), 4),
            "q3":     round(q3, 4),
            "max":    round(min(max(vals), q3 + 1.5 * iqr), 4),
            "count":  len(vals),
        }
    return result

red_box_alc   = boxplot_by_quality(red_rows,   "alcohol")
white_box_alc = boxplot_by_quality(white_rows, "alcohol")

# ── density histogram (alcohol) ───────────────────────────────────────────────

red_alc_hist_labels,   red_alc_hist_counts   = histogram(col(red_rows,   "alcohol"), 12)
white_alc_hist_labels, white_alc_hist_counts = histogram(col(white_rows, "alcohol"), 12)

# ── quality category breakdown (Low ≤5, Medium 6–7, High ≥8) ─────────────────

def quality_category(rows):
    cats = {"Low (≤5)": 0, "Medium (6–7)": 0, "High (≥8)": 0}
    for r in rows:
        q = int(r["quality"])
        if q <= 5:
            cats["Low (≤5)"] += 1
        elif q <= 7:
            cats["Medium (6–7)"] += 1
        else:
            cats["High (≥8)"] += 1
    return cats

red_cat   = quality_category(red_rows)
white_cat = quality_category(white_rows)

# ── top features by absolute correlation ─────────────────────────────────────

def top_features(corr_dict, n=5):
    return sorted(corr_dict.items(), key=lambda x: abs(x[1]), reverse=True)[:n]

red_top   = top_features(red_corr)
white_top = top_features(white_corr)

# ── assemble output ───────────────────────────────────────────────────────────

output = {
    "overview": overview,
    "stats": {
        "red":   red_stats,
        "white": white_stats,
    },
    "quality_distribution": {
        "red":   red_quality_dist,
        "white": white_quality_dist,
    },
    "quality_categories": {
        "red":   red_cat,
        "white": white_cat,
    },
    "correlation_with_quality": {
        "red":   red_corr,
        "white": white_corr,
    },
    "top_features": {
        "red":   red_top,
        "white": white_top,
    },
    "alcohol_vs_quality": {
        "red":   red_alc_vs_q,
        "white": white_alc_vs_q,
    },
    "volatile_acidity_vs_quality": {
        "red":   red_va_vs_q,
        "white": white_va_vs_q,
    },
    "sulphates_vs_quality": {
        "red":   red_sulph_vs_q,
        "white": white_sulph_vs_q,
    },
    "boxplot_alcohol": {
        "red":   red_box_alc,
        "white": white_box_alc,
    },
    "alcohol_histogram": {
        "red":   {"labels": red_alc_hist_labels,   "counts": red_alc_hist_counts},
        "white": {"labels": white_alc_hist_labels, "counts": white_alc_hist_counts},
    },
}

out_path = os.path.join(base, "results.json")
with open(out_path, "w", encoding="utf-8") as f:
    json.dump(output, f, indent=2)

print(f"✅  Analysis complete. Results saved to {out_path}")
print(f"   Red wine rows  : {overview['red_count']}")
print(f"   White wine rows: {overview['white_count']}")
print(f"   Total samples  : {overview['total']}")
print(f"   Missing values : {sum(overview['missing_red'].values()) + sum(overview['missing_white'].values())}")
