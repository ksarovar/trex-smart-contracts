"""Line coverage of the contract sources, measured on the real AVM.

How: with TREX_COVERAGE=1, scripts/trex.py runs every simulation with an execution trace and records the program
counters each application executed (inner transactions included). At the end of the test session this module maps
  pc  --(algod compile sourcemap)-->  TEAL line  --(artifacts/*.approval.puya.map)-->  Python source line
and reports which lines of smart_contracts/ ran. Apps are identified by their on-chain approval program.

  TREX_COVERAGE=1 python -m pytest        # writes coverage/coverage.json and prints the table
"""
import base64
import json
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ARTIFACTS = ROOT / "artifacts"
B64 = {c: i for i, c in enumerate("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/")}


def _vlq(segment: str) -> list[int]:
    out, value, shift = [], 0, 0
    for ch in segment:
        d = B64[ch]
        value += (d & 31) << shift
        if d & 32:
            shift += 5
        else:
            out.append(-(value >> 1) if value & 1 else value >> 1)
            value, shift = 0, 0
    return out


def decode_mappings(mappings: str) -> dict[int, tuple[int, int]]:
    """generated line -> (source index, source line) for the first segment of each generated line."""
    result, src, line = {}, 0, 0
    for gen_line, group in enumerate(mappings.split(";")):
        for k, seg in enumerate(s for s in group.split(",") if s):
            f = _vlq(seg)
            if len(f) >= 4:
                src += f[1]
                line += f[2]
                if k == 0:
                    result[gen_line] = (src, line)
    return result


class Collector:
    def __init__(self) -> None:
        self.pcs: dict[int, set[int]] = defaultdict(set)

    def record(self, simulate_response: dict) -> None:
        for group in simulate_response.get("txn-groups", []):
            for res in group.get("txn-results", []):
                self._walk(res.get("txn-result", {}), res.get("exec-trace") or {})

    def _walk(self, txn_result: dict, trace: dict) -> None:
        txn = txn_result.get("txn", {}).get("txn", {})
        app = txn.get("apid") or txn_result.get("application-index")
        if app and trace:
            for step in trace.get("approval-program-trace", []) or []:
                self.pcs[app].add(step["pc"])
        for inner_res, inner_trace in zip(txn_result.get("inner-txns", []) or [], trace.get("inner-trace", []) or []):
            self._walk(inner_res, inner_trace or {})


def report(chain, collector: Collector) -> dict:
    algod = chain.algorand.client.algod
    by_program: dict[bytes, str] = {}
    pc_to_py: dict[str, dict[int, tuple[str, int]]] = {}
    for teal_file in sorted(ARTIFACTS.glob("*.approval.teal")):
        name = teal_file.name.removesuffix(".approval.teal")
        teal = teal_file.read_text()
        compiled = algod.compile(teal, source_map=True)
        by_program[base64.b64decode(compiled["result"])] = name
        pc_teal = decode_mappings(compiled["sourcemap"]["mappings"])
        pmap = json.loads((ARTIFACTS / f"{name}.approval.puya.map").read_text())
        teal_py = decode_mappings(pmap["mappings"])
        sources = [s[s.index("smart_contracts/"):] if "smart_contracts/" in s else s for s in pmap["sources"]]
        pc_to_py[name] = {pc: (sources[teal_py[tl][0]], teal_py[tl][1] + 1) for pc, (_s, tl) in pc_teal.items() if tl in teal_py}
    executable: dict[str, set[int]] = defaultdict(set)
    covered: dict[str, set[int]] = defaultdict(set)
    for name, mapping in pc_to_py.items():
        for f, ln in mapping.values():
            executable[f].add(ln)
    for app, pcs in collector.pcs.items():
        try:
            program = base64.b64decode(algod.application_info(app)["params"]["approval-program"])
        except Exception:  # noqa: BLE001
            continue
        name = by_program.get(program)
        if not name:
            continue
        for pc in pcs:
            if pc in pc_to_py[name]:
                f, ln = pc_to_py[name][pc]
                covered[f].add(ln)
    rows, total_exec, total_cov = [], 0, 0
    for f in sorted(executable):
        if not f.startswith("smart_contracts/") or "/mocks/" in f:
            continue
        e, c = len(executable[f]), len(covered[f] & executable[f])
        total_exec, total_cov = total_exec + e, total_cov + c
        rows.append({"file": f, "lines": e, "covered": c, "percent": round(100 * c / e, 1) if e else 100.0,
                     "missing": sorted(executable[f] - covered[f])})
    out = {"total": {"lines": total_exec, "covered": total_cov, "percent": round(100 * total_cov / total_exec, 1) if total_exec else 0},
           "files": rows}
    (ROOT / "coverage").mkdir(exist_ok=True)
    (ROOT / "coverage" / "coverage.json").write_text(json.dumps(out, indent=1))
    return out
