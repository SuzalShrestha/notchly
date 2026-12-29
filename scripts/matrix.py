#!/usr/bin/env python3
"""Render docs/ship/feature-matrix.csv to docs/ship/FEATURE_MATRIX.md and print status counts.
Status values: done; done-live-unverified (built and self-tested; a live check was not possible, see proof);
blocked (exact external blocker in the proof column); waiting-owner (needs an integration or scope decision
the owner has not decided on); not-built (a NotchNook feature not built in this run); not-applicable."""
import csv, collections, pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
rows = list(csv.DictReader(open(root / "docs/ship/feature-matrix.csv", newline="")))
allowed = {"done", "done-live-unverified", "blocked", "waiting-owner", "not-built", "not-applicable"}
bad = [r["id"] for r in rows if r["status"] not in allowed]
if bad: sys.exit(f"unknown status in rows: {bad}")
counts = collections.Counter(r["status"] for r in rows)
esc = lambda s: s.replace("|", "\\|").replace("\n", " ")
out = ["# Feature matrix", "",
       "Source of truth: `feature-matrix.csv`. Regenerate with `scripts/matrix.py`.", "",
       "Counts: " + ", ".join(f"{k} {counts[k]}" for k in sorted(counts)) + f", total {len(rows)}", "",
       "Sources: README = README.md, SITE = docs/index.html, CL = CHANGELOG.md, NN = https://getnotchnook.com/ (read 2026-12-28), "
       "BUG = found in this review, BR = branch or worktree named in the row.", "",
       "NotchNook pages read 2026-12-28: getnotchnook.com, /changelog, /faq, /nook, /notch. Not opened or not loaded: /support, /windows/changelog (release notes did not load), Product Hunt and Setapp review pages (seen only in search results), Reddit (no thread found).", "",
       "| id | area | feature | source | before | work | status | proof |", "|---|---|---|---|---|---|---|---|"]
out += ["| " + " | ".join(esc(r[k]) for k in ["id", "area", "feature", "source", "before", "work", "status", "proof"]) + " |" for r in rows]
out += ["", "## Release scope", "",
        "The owner selected [NotchNook](https://getnotchnook.com/) for feature comparison. Another [Notchly](https://github.com/Notchly/Notchly) advertises a macOS notch app. Its repository differs from SuzalShrestha/notchly. Ownership and trademark status remain unconfirmed. The historic README measurement table was removed in 35965a8 with owner approval. Check the name, product similarity, history and existing promotional media before distribution. See provenance.txt.",
        "", "The rows describe function coverage. F20 supports optional organization reports. Consumer subscription allowances are unavailable in these APIs. See TEST_CASES.md for the release checks and the independent review."]
(root / "docs/ship/FEATURE_MATRIX.md").write_text("\n".join(out) + "\n")
print(dict(counts), "total", len(rows))
