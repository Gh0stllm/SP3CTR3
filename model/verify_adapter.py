"""Compare four examples with the exact offline EVM and exercise rejection paths."""
from pathlib import Path
import argparse
import json
from adapter import infer, HERE
from client import live
from client.session import Mismatch

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runtime", required=True)
    runtime = Path(parser.parse_args().runtime)
    for vector in json.loads((HERE / "test-vectors.json").read_text()):
        result = infer(vector["prompt"], runtime)
        actual = dict(result)
        expected = dict(vector["result"])
        for record in actual, expected:
            del record["seconds_including_load"]
        assert actual == expected, (actual, expected)
        assert result["advisory_only"] and result["local_evm"] and isinstance(result["text"], str)
        print("Matched", vector["prompt"], "calls", result["calls"], "stop", result["stop"])
    for prompt, limit in (("", 10), ("hi", 0), ("hi", 513), (" x" * 700, 4)):
        try:
            infer(prompt, runtime, limit)
        except ValueError:
            continue
        raise AssertionError("Input should have been rejected")
    print("Rejected empty input, invalid limits and overlength prompt")
    original = live.verify
    def corrupt(expected, returned):
        modified = bytearray(returned)
        modified[-1] ^= 1
        original(expected, modified)
    live.verify = corrupt
    try:
        infer("What is 36 plus 17?", runtime)
    except Mismatch:
        print("Rejected a changed EVM response with no advisory result")
    else:
        raise AssertionError("Expected a verification error")
    finally:
        live.verify = original
    print("PASS")

if __name__ == "__main__":
    main()
