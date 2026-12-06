# Print the per-entity resource table of a Quartus map or fit report, down to a given depth.
# python tools/map_entities.py <map.rpt|fit.rpt> [max_depth] [min_size] [root_substring]
# Map reports: size is combinational ALUTs. Fit reports: size is "ALMs needed".
import sys


def entity_rows(lines, fit):
    """Yield (depth, cols) for each row of the report's resource-by-entity table; cols[1] is the node name."""
    title = "; Fitter Resource Utilization by Entity" if fit else "; Analysis & Synthesis Resource Utilization by Entity"
    start = next((i for i, l in enumerate(lines) if l.startswith(title)), None)
    if start is None:
        raise ValueError(f"no '{title[2:]}' table in the report")
    for l in lines[start + 4:]:
        if not l.startswith(";"):
            if l.startswith("+"):
                continue
            break
        node = l.split(";")[1]
        yield (len(node) - len(node.lstrip(" "))) // 3, [c.strip() for c in l.split(";")]


def size(cols):
    return float(cols[2].split("(")[0].replace(",", ""))


def main(argv):
    path = argv[0]
    max_depth = int(argv[1]) if len(argv) > 1 else 3
    min_size = float(argv[2]) if len(argv) > 2 else 100
    root = argv[3] if len(argv) > 3 else None
    fit = path.endswith(".fit.rpt")
    lines = open(path, encoding="utf-8", errors="replace").read().splitlines()
    base = None
    for depth, cols in entity_rows(lines, fit):
        if root:
            if base is None:
                if root not in cols[1]:
                    continue
                base = depth
            elif depth <= base:
                break
            depth -= base
        if depth > max_depth:
            continue
        if size(cols) < min_size and depth > 0:
            continue
        if fit:
            print(f"{'  ' * depth}{cols[1][:70]:<{72 - 2 * depth}} ALMs {cols[2]:>18}  ALUT {cols[7]:>15}  REG {cols[8]:>15}  M10K {cols[11]:>4}  DSP {cols[12]}")
        else:
            print(f"{'  ' * depth}{cols[1][:70]:<{72 - 2 * depth}} ALUT {cols[2]:>15}  REG {cols[3]:>15}  MEM {cols[4]:>9}  DSP {cols[5]}")


if __name__ == "__main__":
    main(sys.argv[1:])
