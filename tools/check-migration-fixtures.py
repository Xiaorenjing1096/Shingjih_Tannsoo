"""核对迁移前样本的 SHA-256 和清单字段。实际迁移还需用游戏载入样本副本验收。"""

import argparse
import hashlib
import json
import re
import sys
from pathlib import Path


DEFAULT_MANIFEST = Path(__file__).resolve().parents[1] / "qa/fixtures/0.14.0/manifest.json"


def value_at(document, pointer):
    if pointer == "":
        return document
    if not pointer.startswith("/") or re.search(r"~(?![01])", pointer):
        raise ValueError("JSON Pointer 格式不正确")
    current = document
    for segment in pointer[1:].split("/"):
        key = segment.replace("~1", "/").replace("~0", "~")
        if isinstance(current, dict) and key in current:
            current = current[key]
        elif isinstance(current, list) and re.fullmatch(r"0|[1-9][0-9]*", key):
            index = int(key)
            if index >= len(current):
                raise ValueError(f"数组下标 {index} 超出范围")
            current = current[index]
        else:
            raise ValueError(f"找不到字段或数组元素 {key!r}")
    return current


def same_json(actual, expected):
    # JSON booleans and numbers differ, including when nested in arrays or objects.
    if isinstance(expected, bool) or isinstance(actual, bool):
        return actual is expected
    if isinstance(expected, list):
        return (isinstance(actual, list) and len(actual) == len(expected)
                and all(same_json(a, b) for a, b in zip(actual, expected)))
    if isinstance(expected, dict):
        return (isinstance(actual, dict) and actual.keys() == expected.keys()
                and all(same_json(actual[k], expected[k]) for k in expected))
    return actual == expected


def check_fixture(base_dir, entry):
    for key in ("file", "sha256", "slot"):
        if not isinstance(entry.get(key), str) or not entry[key]:
            raise ValueError(f"清单缺少有效的 {key}")
    if Path(entry["file"]).is_absolute():
        raise ValueError("file 应相对于清单目录")
    if not re.fullmatch(r"[0-9a-fA-F]{64}", entry["sha256"]):
        raise ValueError("sha256 应为 64 位十六进制")
    checks = entry.get("checks")
    if not isinstance(checks, dict) or not checks:
        raise ValueError("checks 应包含至少一个待核对的字段")
    data = (base_dir / entry["file"]).read_bytes()
    digest = hashlib.sha256(data).hexdigest()
    errors = []
    if digest != entry["sha256"].lower():
        errors.append(f"SHA-256 与清单不符，实际为 {digest}")
    document = json.loads(data)
    for pointer, expected in checks.items():
        try:
            actual = value_at(document, pointer)
            if not same_json(actual, expected):
                errors.append(f"{pointer!r} 应为 {expected!r}，实际为 {actual!r}")
        except ValueError as exc:
            errors.append(f"{pointer!r} {exc}")
    return errors


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, default=DEFAULT_MANIFEST, help="待校验的清单路径")
    manifest = parser.parse_args().manifest
    try:
        document = json.loads(manifest.read_bytes())
        fixtures = document.get("fixtures") if isinstance(document, dict) else None
        if not isinstance(fixtures, list) or not fixtures:
            raise ValueError("清单需包含非空 fixtures 数组")
    except (ValueError, OSError) as exc:
        print(f"FAIL {manifest}：{exc}", file=sys.stderr)
        return 1

    failures = 0
    for index, entry in enumerate(fixtures):
        label = f"fixtures[{index}]"
        try:
            if not isinstance(entry, dict):
                raise ValueError("条目应为对象")
            label = entry.get("file") or label
            errors = check_fixture(manifest.parent, entry)
        except (ValueError, OSError) as exc:
            errors = [str(exc)]
        if errors:
            failures += 1
            for error in errors:
                print(f"FAIL {label}：{error}", file=sys.stderr)
        else:
            print(f"PASS {label}  SHA-256 + {len(entry['checks'])} 项字段")

    print(f"迁移前样本校验 {len(fixtures) - failures}/{len(fixtures)}。实际迁移须另用游戏验证。")
    return int(failures > 0)


if __name__ == "__main__":
    sys.exit(main())
