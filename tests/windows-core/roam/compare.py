#!/usr/bin/env python3
"""逐行比 Swift / C++ 两边的漫游输出：去掉数字后的骨架必须一样，数字允许差 TOL 以内。"""
import re
import sys

TOL = 0.05
NUM = re.compile(r"-?\d+(?:\.\d+)?")


def split(line):
    return NUM.sub("#", " ".join(line.split())), [float(x) for x in NUM.findall(line)]


def main(swift_path, cpp_path):
    with open(swift_path, encoding="utf-8") as fh:
        swift = fh.read().splitlines()
    with open(cpp_path, encoding="utf-8") as fh:
        cpp = fh.read().splitlines()
    max_diff = 0.0
    for i, (a, b) in enumerate(zip(swift, cpp)):
        sa, na = split(a)
        sb, nb = split(b)
        if sa != sb or len(na) != len(nb):
            print(f"line {i + 1}: structure differs\n  swift: {a}\n  c++:   {b}")
            return 1
        for x, y in zip(na, nb):
            d = abs(x - y)
            max_diff = max(max_diff, d)
            if d > TOL + 1e-9:
                print(f"line {i + 1}: |{x} - {y}| = {d:.4f} > {TOL}\n  swift: {a}\n  c++:   {b}")
                return 1
    if len(swift) != len(cpp):
        print(f"line count differs: swift {len(swift)}, c++ {len(cpp)}")
        return 1
    print(f"OK: {len(swift)} lines identical in structure, max numeric difference {max_diff:.4f} (tolerance {TOL})")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1], sys.argv[2]))
