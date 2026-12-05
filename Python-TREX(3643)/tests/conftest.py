import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "scripts"))

if os.environ.get("TREX_COVERAGE"):
    import coverage as _cov  # scripts/coverage.py (shadows the PyPI package on purpose; not installed here)
    import trex

    trex.COLLECTOR = _cov.Collector()

    def pytest_sessionfinish(session, exitstatus):  # noqa: ARG001
        result = _cov.report(trex.Chain(), trex.COLLECTOR)
        w = max(len(r["file"]) for r in result["files"])
        print(f"\n\n{'contract source (smart_contracts/)':{w}}  lines  covered      %")
        for r in result["files"]:
            print(f"{r['file']:{w}}  {r['lines']:5}  {r['covered']:7}  {r['percent']:5.1f}")
        t = result["total"]
        print(f"{'TOTAL':{w}}  {t['lines']:5}  {t['covered']:7}  {t['percent']:5.1f}\n")
