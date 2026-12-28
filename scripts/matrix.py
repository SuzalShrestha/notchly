#!/usr/bin/env python3
"""Render docs/ship/feature-matrix.csv to docs/ship/FEATURE_MATRIX.md and print status counts.
Status values: done, done-live-unverified (built and self-tested; a live check was not possible, see proof),
blocked (exact blocker in the work column)."""
import csv, collections, pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
rows = list(csv.DictReader(open(root / "docs/ship/feature-matrix.csv", newline="")))
allowed = {"done", "done-live-unverified", "blocked"}
bad = [r["id"] for r in rows if r["status"] not in allowed]
if bad: sys.exit(f"unknown status in rows: {bad}")
counts = collections.Counter(r["status"] for r in rows)
esc = lambda s: s.replace("|", "\\|").replace("\n", " ")
out = ["# Feature matrix", "",
       "Source of truth: `feature-matrix.csv`. Regenerate with `scripts/matrix.py`.", "",
       "Counts: " + ", ".join(f"{k} {counts[k]}" for k in sorted(counts)) + f", total {len(rows)}", "",
       "Sources: README = README.md, SITE = docs/index.html, CL = CHANGELOG.md, NN = https://getnotchnook.com/ (read 2026-12-28), "
       "BUG = found in this review, BR = branch or worktree named in the row.", "",
       "| id | area | feature | source | before | work | status | proof |", "|---|---|---|---|---|---|---|---|"]
out += ["| " + " | ".join(esc(r[k]) for k in ["id", "area", "feature", "source", "before", "work", "status", "proof"]) + " |" for r in rows]
(root / "docs/ship/FEATURE_MATRIX.md").write_text("\n".join(out) + "\n")
print(dict(counts), "total", len(rows))
