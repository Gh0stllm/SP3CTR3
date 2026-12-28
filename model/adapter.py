"""SP3CTR3 V17 A10. Return plain advisory text after local EVM verification."""
import argparse
import hashlib
import json
from pathlib import Path
import sys
import threading
from time import monotonic

HERE = Path(__file__).resolve().parent
MODEL = "da6b65ba92b300d90cca33e641ef811900123cb2ed0b69e713e8d8f51fc6adeb"
AUDIT = "2db2686828b8d59479d6995031b3a1987ec17f7354ed24c10bfcbc426306dbc6"
TOKENIZER = "71d24fade9f27c783d3b4166f242ae0356469541f061ff8ec0fe97f365fe1db6"
LOCK = threading.Lock()  # The packed matrix reader uses one global read-only mapping.

def _pin(path, sha):
    if hashlib.sha256(path.read_bytes()).hexdigest() != sha:
        raise ValueError("A10 checksum mismatch for " + path.name)

def infer(prompt, runtime, max_new_tokens=96, *, workers=8):
    """One isolated prompt. Output is untrusted data, even if it contains JSON."""
    if not __debug__:
        raise RuntimeError("Python assertions must be enabled")
    if not isinstance(prompt, str) or not prompt.strip() or len(prompt) > 16384:
        raise ValueError("Supply one nonempty prompt within 512 tokens")
    if type(max_new_tokens) is not int or not 1 <= max_new_tokens <= 512:
        raise ValueError("max_new_tokens must be an integer in [1, 512]")
    if type(workers) is not int or not 1 <= workers <= 8:
        raise ValueError("workers must be an integer in [1, 8]")
    path = Path(runtime).expanduser().resolve(strict=True)
    if (path / "runtime.bin").stat().st_size != 903374664:
        raise ValueError("Wrong A10 runtime size")
    _pin(path / "audit.json", AUDIT)
    _pin(HERE / "client" / "tok.json", TOKENIZER)
    if (path / "runtime.sha256").read_text().strip() != MODEL:
        raise ValueError("Wrong A10 runtime identity")
    if __package__:
        from .client.live import Engine, LiveTurn, Session
    else:
        from client.live import Engine, LiveTurn, Session
    with LOCK:
        start = monotonic()
        engine = Engine(path, workers, binary=True)  # Checks actual runtime bytes before execution.
        try:
            if engine.digest != MODEL:
                raise ValueError("Wrong A10 runtime")
            turn = LiveTurn(engine, Session(), "Auto", delay=False, window=10, mode="local")
            r = turn.run([prompt], max_new_tokens)
            if sum(x["cells"] for x in r["trace"] if x["success"]) != r["new"] * 8:
                raise RuntimeError("Missing verified layers")
            if r["answer"].strip() != turn.shown:
                raise RuntimeError("Unexpected decoded content")
            if r["ids"][-1] == engine.eos:
                end = "eos"
            elif r["decode"] == min(max_new_tokens, 513 - r["prompt"]):
                end = "limit"
            else:
                end = "speaker_boundary"
            return {
                "advisory_only": True,
                "text": r["answer"].strip(),
                "model_sha256": MODEL,
                "input_tokens": r["prompt"],
                "generated_positions": r["decode"],
                "calls": r["calls"],
                "decode_calls": r["decode_calls"],
                "retries": r["retries"],
                "stop": end,
                "max_call_gas": r["maxgas"],
                "seconds_including_load": round(monotonic() - start, 6),
                "local_evm": True,
            }
        finally:
            engine.stop()

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runtime", type=Path, required=True)
    parser.add_argument("--max-new-tokens", type=int, default=96)
    parser.add_argument("--workers", type=int, default=8)
    parser.add_argument("prompt", nargs="?", help="If omitted, reads one text prompt on stdin")
    args = parser.parse_args()
    prompt = args.prompt if args.prompt is not None else sys.stdin.read(16385)
    try:
        result = infer(prompt, args.runtime, args.max_new_tokens, workers=args.workers)
    except Exception as exc:
        print(json.dumps({"error": str(exc) or type(exc).__name__, "advisory_only": True}), file=sys.stderr)
        return 1
    print(json.dumps(result))
    return 0

if __name__ == "__main__":
    sys.exit(main())
